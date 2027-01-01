import Foundation
import Networking
import Testing
import TransactionKit
@testable import YNAB_Reconciler

/// Saver interest in the app (plan 034): what is read, the one row, and sending.
@MainActor
struct SaverInterestAppTests {
    /// Plays Up and YNAB with entries kept per account, so a refresh and a send both work on it.
    nonisolated private final class FakeBanks: HTTPTransport, @unchecked Sendable {
        struct Entry {
            var id: String
            var date = "2027-01-01"
            var amount: Int
            var payee = "Interest"
            var category: String?
            var transferAccount: String?
            var isSplit = false
        }

        private let lock = NSLock()
        private var _entries: [String: [Entry]] = [:]
        private var _up: [String: [String]] = [:]
        private var _log: [String] = []
        private var _posts: [YNABCreateRequest] = []
        private var _failing: [String: Int] = [:]
        private var _rejectedToken: String?
        private var _createStatus = 201
        private var _saves: (Int) -> Bool = { _ in true }
        private var _hiddenReads = 0
        private var _categories = ["groceries": "Groceries", "trip": "Holiday trip", "fund": "Emergency fund"]

        private func locked<T>(_ body: () -> T) -> T { lock.withLock(body) }

        /// YNAB account ID to its entries.
        var entries: [String: [Entry]] { get { locked { _entries } } set { locked { _entries = newValue } } }
        /// Up account ID to its transactions, as JSON.
        var up: [String: [String]] { get { locked { _up } } set { locked { _up = newValue } } }
        /// Every request as "GET up/accounts/…" or "POST ynab/plans/…", with its query.
        var log: [String] { get { locked { _log } } set { locked { _log = newValue } } }
        var posts: [YNABCreateRequest] { locked { _posts } }
        /// The status for any request whose log line contains the key.
        var failing: [String: Int] { get { locked { _failing } } set { locked { _failing = newValue } } }
        /// A token that reads of Saver accounts in YNAB reject.
        var rejectedToken: String? { get { locked { _rejectedToken } } set { locked { _rejectedToken = newValue } } }
        var createStatus: Int { get { locked { _createStatus } } set { locked { _createStatus = newValue } } }
        /// Which entries of a create YNAB keeps, by position.
        var saves: (Int) -> Bool { get { locked { _saves } } set { locked { _saves = newValue } } }
        /// How many reads of Saver accounts after a create still miss what was saved.
        var hiddenReads: Int { get { locked { _hiddenReads } } set { locked { _hiddenReads = newValue } } }
        var categories: [String: String] { get { locked { _categories } } set { locked { _categories = newValue } } }

        func reads(of accountID: String) -> [String] {
            log.filter { $0.hasPrefix("GET") && $0.contains("/accounts/\(accountID)/transactions") }
        }

        private func entriesBody(_ accountID: String, since: String) -> String {
            locked {
                var all = _entries[accountID] ?? []
                if accountID != "everyday", _posts.count > 0, _hiddenReads > 0 {
                    _hiddenReads -= 1
                    all.removeAll { $0.id.hasPrefix("saved") }
                }
                let items = all.filter { $0.date >= since }.map { entry in
                    let category = entry.category.map { #""category_id":"\#($0)","category_name":"\#($0)","# } ?? ""
                    let transfer = entry.transferAccount.map { #""transfer_account_id":"\#($0)","# } ?? ""
                    let split = entry.isSplit ? #""subtransactions":[{}],"# : ""
                    return #"{"id":"\#(entry.id)","date":"\#(entry.date)","amount":\#(entry.amount),"payee_name":"\#(entry.payee)",\#(category)\#(transfer)\#(split)"cleared":"cleared","deleted":false}"#
                }
                return #"{"data":{"transactions":[\#(items.joined(separator: ","))]}}"#
            }
        }

        private static let upAccounts = [("spending", "2Up Spending", "TRANSACTIONAL"), ("holiday", "Holiday", "SAVER"), ("rainy", "Rainy day", "SAVER"), ("gifts", "Gifts", "SAVER")]
            .map { #"{"id":"\#($0.0)","attributes":{"displayName":"\#($0.1)","accountType":"\#($0.2)","ownershipType":"JOINT","balance":{"valueInBaseUnits":100000}}}"# }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let url = request.url!
            let isUp = url.host() == "api.up.com.au"
            let path = url.path()
            let line = "\(request.httpMethod ?? "GET") \(isUp ? "up" : "ynab")\(path)?\(url.query() ?? "")"
            locked { _log.append(line) }
            func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
                (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if let status = failing.first(where: { line.contains($0.key) })?.value { return answer(status, "{}") }
            let parts = path.split(separator: "/").map(String.init)
            if isUp {
                if path.hasSuffix("/transactions") {
                    let items = up[parts[parts.count - 2]] ?? []
                    return answer(200, #"{"data":[\#(items.joined(separator: ","))],"links":{"next":null}}"#)
                }
                return answer(200, path.hasSuffix("/accounts")
                    ? #"{"data":[\#(Self.upAccounts.joined(separator: ","))],"links":{"next":null}}"#
                    : #"{"data":\#(Self.upAccounts[0])}"#)
            }
            if request.httpMethod == "POST" {
                let sent = try JSONDecoder().decode(YNABCreateRequest.self, from: request.httpBody ?? Data())
                locked {
                    _posts.append(sent)
                    for (index, transaction) in sent.transactions.enumerated() where _saves(index) {
                        _entries[transaction.accountID, default: []].append(Entry(
                            id: "saved-\(_posts.count)-\(index)",
                            date: transaction.date.description,
                            amount: transaction.amount,
                            payee: transaction.payeeName ?? "Transfer",
                            category: transaction.categoryID,
                            transferAccount: transaction.payeeID?.replacingOccurrences(of: "payee-", with: "")
                        ))
                    }
                }
                let ids = sent.transactions.indices.map { #""new-\#($0)""# }.joined(separator: ",")
                return answer(createStatus, #"{"data":{"transaction_ids":[\#(ids)]}}"#)
            }
            if path.hasSuffix("/transactions") {
                let accountID = parts[parts.count - 2]
                if accountID != "everyday", let rejectedToken,
                   request.value(forHTTPHeaderField: "Authorization") == "Bearer \(rejectedToken)" {
                    return answer(401, "{}")
                }
                let since = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value ?? ""
                return answer(200, entriesBody(accountID, since: since))
            }
            if path.hasSuffix("/categories") {
                let all = categories.sorted { $0.key < $1.key }.map { #"{"id":"\#($0.key)","name":"\#($0.value)","internal":false,"hidden":false,"deleted":false}"# }
                return answer(200, #"{"data":{"category_groups":[{"id":"g","name":"G","internal":false,"hidden":false,"deleted":false,"categories":[\#(all.joined(separator: ","))]},{"id":"i","name":"Internal Master Category","internal":true,"hidden":false,"deleted":false,"categories":[{"id":"rta","name":"Inflow: Ready to Assign","internal":true,"hidden":false,"deleted":false}]}]}}"#)
            }
            if path.hasSuffix("/payees") { return answer(200, #"{"data":{"payees":[]}}"#) }
            if path.hasSuffix("/accounts") {
                let accounts = ["everyday", "y-holiday", "y-rainy", "y-other"].map {
                    #"{"id":"\#($0)","name":"\#($0.uppercased())","type":"savings","closed":false,"deleted":false,"balance":1000000,"on_budget":true,"transfer_payee_id":"payee-\#($0)"}"#
                }
                return answer(200, #"{"data":{"accounts":[\#(accounts.joined(separator: ","))]}}"#)
            }
            return answer(200, #"{"data":{"account":{"balance":1000000}}}"#)
        }
    }

    nonisolated private static func upItem(
        _ id: String, _ cents: Int, _ day: String = "2027-01-01",
        type: String = "Interest", description: String = "Interest", other: String? = nil
    ) -> String {
        let relationships = other.map { #","relationships":{"transferAccount":{"data":{"id":"\#($0)"}}}"# } ?? ""
        return #"{"id":"\#(id)","attributes":{"status":"SETTLED","description":"\#(description)","rawText":null,"transactionType":"\#(type)","createdAt":"\#(day)T03:00:00+11:00","amount":{"valueInBaseUnits":\#(cents)}}\#(relationships)}"#
    }

    private let suiteName = "SaverInterestAppTests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }
    private func cleanUp() { defaults.removePersistentDomain(forName: suiteName) }

    /// Holiday has $6.20 and a move, Rainy day $14.35, and Gifts nothing. Greengrocer is to enter.
    private func banks() -> FakeBanks {
        let banks = FakeBanks()
        banks.up = [
            "spending": [Self.upItem("shop", -8_420, "2027-01-04", type: "Purchase", description: "Greengrocer")],
            "holiday": [Self.upItem("i-holiday", 620), Self.upItem("move", 5_000, type: "Transfer", other: "spending")],
            "rainy": [Self.upItem("i-rainy", 1_435)]
        ]
        banks.entries = ["y-rainy": [.init(id: "old", date: "2026-12-01", amount: 13_900, category: "fund")]]
        return banks
    }

    nonisolated private static let links: [String: SaverLink] = [
        "holiday": .ynabAccount(id: "y-holiday"),
        "rainy": .ynabAccount(id: "y-rainy"),
        "gifts": .notInYNAB
    ]

    private func makeModel(
        _ banks: FakeBanks,
        setting: Bool? = true,
        links: [String: SaverLink] = links,
        credentials: (any CredentialStore)? = nil,
        relay: (any YNABTokenRelaying)? = nil,
        log: (any PushedLogStorage)? = nil
    ) -> ReconcileViewModel {
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: credentials ?? PreviewCredentialStore(),
            pushedLogStorage: log ?? MemoryPushedLogStorage(),
            transport: banks,
            tokenRelay: relay,
            confirmOwner: { true },
            pause: { _ in }
        )
        model.upToken = "up-placeholder"
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "everyday"
        model.settings.upAccountID = "spending"
        model.settings.sharedAccount = true
        model.settings.saverInterest = setting
        model.settings.clearSaverSide = false
        model.settings.startDate = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        model.setSaverLinks(links)
        return model
    }

    private func refreshed(_ banks: FakeBanks, links: [String: SaverLink] = links) async -> ReconcileViewModel {
        let model = makeModel(banks, links: links)
        await model.refresh()
        #expect(model.lastRefreshDate != nil)
        return model
    }

    private func rows(_ group: ActionGroup.ID, in model: ReconcileViewModel) -> [ActionRow] {
        model.actionGroups.first { $0.id == group }?.rows ?? []
    }

    private func interestRow(in model: ReconcileViewModel) -> ActionRow? {
        rows(.add, in: model).first { $0.id == ActionRow.interestID }
    }

    private func suggestion(for id: String, in model: ReconcileViewModel) throws -> String? {
        model.suggestedCategory(for: try #require(model.interestToEnter.first { $0.id == id }))?.id
    }

    /// Ticks the interest and, with `everyday`, Greengrocer, and opens the review.
    private func reviewing(_ banks: FakeBanks, everyday: Bool = false, log: (any PushedLogStorage)? = nil) async throws -> ReconcileViewModel {
        let model = makeModel(banks, log: log)
        await model.refresh()
        model.toggleSelection(for: try #require(interestRow(in: model)))
        if everyday {
            let shop = try #require(rows(.add, in: model).first { $0.id == "shop" })
            model.setCategory(YNABCategory(id: "groceries", name: "Groceries"), for: shop)
        }
        model.prepareReview()
        #expect(model.review?.rows.count == (everyday ? 3 : 2))
        banks.log = []
        return model
    }

    // MARK: Reading

    @Test(arguments: [nil, false] as [Bool?])
    func withoutAYesNothingMoreIsRead(setting: Bool?) async {
        defer { cleanUp() }
        let banks = banks()
        let model = makeModel(banks, setting: setting)
        await model.refresh()
        #expect(model.lastRefreshDate != nil)
        for id in ["holiday", "rainy", "gifts", "y-holiday", "y-rainy", "y-other"] { #expect(banks.reads(of: id).isEmpty) }
        #expect(rows(.add, in: model).map(\.id) == ["shop"])
        #expect(model.statusMessage == nil)
    }

    @Test func onlySaversWithInterestHaveTheirYNABAccountRead() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.up["rainy"] = []
        let model = await refreshed(banks)
        #expect(banks.reads(of: "holiday").count == 1)
        #expect(banks.reads(of: "rainy").count == 1)
        #expect(banks.reads(of: "gifts").isEmpty)
        #expect(banks.reads(of: "y-holiday").count == 1)
        #expect(banks.reads(of: "y-rainy").isEmpty)
        #expect(banks.reads(of: "y-other").isEmpty)
        #expect(model.interestToEnter.map(\.id) == ["i-holiday"])
        #expect(model.reconciliation?.totals.identityHolds == true)
        #expect(model.reconciliation?.adds.map(\.upID) == ["shop"])
    }

    @Test func allAccountsAndNoLinksReadNothingMore() async {
        defer { cleanUp() }
        let unlinked = banks()
        _ = await refreshed(unlinked, links: [:])
        #expect(unlinked.reads(of: "holiday").isEmpty)
        let all = banks()
        let model = makeModel(all)
        model.settings.upAccountID = ""
        await model.refresh()
        #expect(all.reads(of: "holiday").isEmpty)
        #expect(model.interestToEnter.isEmpty)
    }

    @Test func anEntryJustBeforeTheStartDateMatches() async {
        defer { cleanUp() }
        let banks = banks()
        banks.entries["y-holiday"] = [.init(id: "early", date: "2026-12-26", amount: 6_200, payee: "Bonus")]
        #expect(await refreshed(banks).interestToEnter.map(\.id) == ["i-rainy"])
    }

    @Test(arguments: ["up/api/v1/accounts/rainy/transactions", "/accounts/y-rainy/transactions"])
    func aFailedReadKeepsTheRefresh(path: String) async {
        defer { cleanUp() }
        let banks = banks()
        banks.failing = [path: 400]
        let model = await refreshed(banks)
        #expect(model.statusMessage == ReconcileViewModel.interestNotCheckedMessage)
        #expect(model.interestToEnter.isEmpty)
        #expect(rows(.add, in: model).map(\.id) == ["shop"])

        banks.failing = [:]
        await model.refresh()
        #expect(model.statusMessage == nil)
        #expect(model.interestToEnter.count == 2)
    }

    nonisolated private struct Session: CredentialStore {
        func save(_ value: String, for credential: Credential) throws {}
        func value(for credential: Credential) throws -> String? {
            credential == .ynabToken ? "old" : credential == .ynabRefreshToken ? "renewal" : nil
        }
        func remove(_ credential: Credential) throws {}
    }

    nonisolated private struct Relay: YNABTokenRelaying {
        let tokens = YNABTokens(accessToken: "new", refreshToken: "renewal-2", expiresAt: Date(timeIntervalSinceNow: 7_200))
        func exchange(code: String, codeVerifier: String) async throws(YNABRelayError) -> YNABTokens { tokens }
        func refresh(refreshToken: String) async throws(YNABRelayError) -> YNABTokens { tokens }
    }

    @Test func aRejectedTokenThereIsRenewed() async {
        defer { cleanUp() }
        let banks = banks()
        banks.rejectedToken = "old"
        let model = makeModel(banks, credentials: Session(), relay: Relay())
        await model.refresh()
        #expect(model.ynabToken == "new")
        #expect(model.statusMessage == nil)
        #expect(model.interestToEnter.count == 2)
    }

    // MARK: Categories

    @Test func aPastInterestEntryDecidesTheCategory() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.entries["y-holiday"] = [
            .init(id: "a", date: "2026-10-01", amount: 5_000, payee: "INTÉREST paid", category: "groceries"),
            .init(id: "b", date: "2026-11-01", amount: 5_000, payee: "Gift", category: "fund"),
            .init(id: "c", date: "2026-11-02", amount: -5_000, category: "fund"),
            .init(id: "d", date: "2026-11-03", amount: 5_000, category: "fund", transferAccount: "everyday"),
            .init(id: "e", date: "2026-11-04", amount: 5_000, category: "fund", isSplit: true)
        ]
        let model = await refreshed(banks)
        #expect(try suggestion(for: "i-holiday", in: model) == "groceries")
        #expect(try suggestion(for: "i-rainy", in: model) == "fund")
    }

    @Test func thenTheEntryMatchedToInterest() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.up["holiday"]?.append(Self.upItem("i-holiday-2", 700, "2027-01-20"))
        banks.entries["y-holiday"] = [.init(id: "a", amount: 6_200, payee: "Bonus", category: "groceries")]
        #expect(try suggestion(for: "i-holiday-2", in: await refreshed(banks)) == "groceries")
    }

    @Test func thenTheOnlyCategoryTheSaverCoversAndThenItsName() async throws {
        defer { cleanUp() }
        let banks = banks()
        #expect(try suggestion(for: "i-holiday", in: await refreshed(banks)) == "trip")
        banks.entries["everyday"] = [
            .init(id: "p", date: "2026-12-10", amount: -5_000, payee: "Shop", category: "groceries"),
            .init(id: "t", date: "2026-12-10", amount: 5_000, payee: "Transfer", transferAccount: "y-holiday")
        ]
        #expect(try suggestion(for: "i-holiday", in: await refreshed(banks)) == "groceries")
        // With two, neither counts.
        banks.entries["everyday"]? += [
            .init(id: "p2", date: "2026-12-12", amount: -6_000, payee: "Shop", category: "fund"),
            .init(id: "t2", date: "2026-12-12", amount: 6_000, payee: "Transfer", transferAccount: "y-holiday")
        ]
        #expect(try suggestion(for: "i-holiday", in: await refreshed(banks)) == "trip")
    }

    @Test func anAccountWithTwoSaversOnlyGoesByName() async throws {
        defer { cleanUp() }
        let banks = banks()
        let both: [String: SaverLink] = ["holiday": .ynabAccount(id: "y-rainy"), "rainy": .ynabAccount(id: "y-rainy")]
        let model = await refreshed(banks, links: both)
        #expect(banks.reads(of: "y-rainy").count == 1)
        #expect(try suggestion(for: "i-holiday", in: model) == "trip")
        #expect(try suggestion(for: "i-rainy", in: model) == nil)
    }

    @Test func readyToAssignIsNeverSuggestedButCanBeChosen() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.entries["y-rainy"] = [.init(id: "old", date: "2026-12-01", amount: 13_900, category: "rta")]
        let model = await refreshed(banks)
        #expect(try suggestion(for: "i-rainy", in: model) == nil)
        let rainy = try #require(model.interestToEnter.first { $0.id == "i-rainy" })
        #expect(model.offersReadyToAssign(for: rainy))
        model.setCategory(model.readyToAssign, for: rainy)
        #expect(model.selectedCategory(for: rainy)?.id == "rta")
    }

    // MARK: The row

    @Test func allInterestIsOneRowWithOneTick() async throws {
        defer { cleanUp() }
        let model = await refreshed(banks())
        let row = try #require(rows(.add, in: model).first)
        #expect(row.id == ActionRow.interestID)
        #expect(row.title == "Saver interest")
        #expect(row.saverCountText == "2 Savers")
        #expect(row.balanceEffectCents == 2_055)
        #expect(model.interestLine(for: row.payments) == .suggested("Each Saver's own category"))
        #expect(model.resultTitle == "2 to sort")
        #expect(model.actionGroups.first { $0.id == .add }?.subtotalCents == 2_055 - 8_420)
        #expect(model.selectedSendCount == 0)

        model.toggleSelection(for: row)
        #expect(model.isInterestSelected)
        #expect(model.selectedSendCount == 1)
        #expect(model.selectedRowIDs == ["i-holiday", "i-rainy"])
        #expect(model.interestLine(for: row.payments) == .settled("Each Saver's own category"))

        model.toggleSelection(for: row)
        #expect(model.selectedRowIDs.isEmpty)
        #expect(model.interestLine(for: row.payments) == .settled("Each Saver's own category"))
    }

    @Test func oneSaverIsNamed() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.up["rainy"] = []
        banks.up["holiday"]?.append(Self.upItem("i-holiday-2", 700, "2027-01-20"))
        let model = await refreshed(banks)
        let row = try #require(interestRow(in: model))
        #expect(row.title == "Holiday interest")
        #expect(row.saverCountText == nil)
        #expect(row.date.description == "2027-01-20")
        #expect(model.interestLine(for: row.payments) == .suggested("Holiday trip"))
    }

    @Test func aPaymentWithoutACategoryBlocksTheTickAndChoosingNeverTicks() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.categories["trip"] = nil
        let model = await refreshed(banks)
        let row = try #require(interestRow(in: model))
        #expect(model.interestLine(for: row.payments) == .needed("Choose a category"))
        model.toggleSelection(for: row)
        #expect(model.selectedRowIDs.isEmpty)
        for payment in row.payments {
            model.setCategory(YNABCategory(id: "groceries", name: "Groceries"), for: payment)
            #expect(model.selectedRowIDs.isEmpty)
        }
        model.toggleSelection(for: row)
        #expect(model.isInterestSelected)
        model.setCategory(nil, for: row.payments[0])
        #expect(model.selectedRowIDs.isEmpty)
    }

    @Test func aNewPaymentOrALostCategoryUnticksAll() async throws {
        defer { cleanUp() }
        let banks = banks()
        let model = await refreshed(banks)
        model.toggleSelection(for: try #require(interestRow(in: model)))
        await model.refresh()
        #expect(model.isInterestSelected)

        banks.up["holiday"]?.append(Self.upItem("i-holiday-2", 700, "2027-01-20"))
        await model.refresh()
        #expect(model.selectedRowIDs.isEmpty)

        model.toggleSelection(for: try #require(interestRow(in: model)))
        #expect(model.selectedRowIDs.count == 3)
        banks.categories["trip"] = nil
        await model.refresh()
        #expect(model.selectedRowIDs.isEmpty)
        #expect(!model.canSelectInterest)
    }

    @Test func clearingTheLogNeverLeavesInterestPartlyTicked() async throws {
        defer { cleanUp() }
        let model = await refreshed(banks())
        model.pushedLog = ["i-rainy": Date()]
        model.toggleSelection(for: try #require(interestRow(in: model)))
        #expect(model.selectedRowIDs == ["i-holiday"])
        model.clearPushedLog()
        #expect(model.interestToEnter.count == 2)
        #expect(model.selectedRowIDs.isEmpty)
    }

    @Test func aCorrectionNamesTheAccount() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.entries["y-rainy"]?.append(.init(id: "typo", amount: 14_050, category: "fund"))
        let model = await refreshed(banks)
        let row = try #require(rows(.amend, in: model).first)
        #expect(row.title == "Rainy day interest")
        #expect(row.amend?.currentCents == 1_405)
        #expect(row.amend?.correctedCents == 1_435)
        #expect(row.whatToDo?.hasPrefix("In YNAB, in Y-RAINY, change the amount of the Interest entry") == true)
        #expect(row.ynabEntry?.payee == "Interest")
        #expect(model.resultTitle == "3 to sort")
    }

    @Test func interestStillToEnterOrCorrectIsADiscrepancy() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.up["spending"] = []
        var model = await refreshed(banks)
        #expect(model.accountBalances?.differenceCents == 0)
        #expect(!model.hasNoDiscrepancies)
        #expect(model.resultTitle == "1 to sort")

        banks.entries["y-holiday"] = [.init(id: "h", amount: 6_200)]
        banks.entries["y-rainy"] = [.init(id: "r", amount: 14_050)]
        model = await refreshed(banks)
        #expect(rows(.add, in: model).isEmpty)
        #expect(!model.hasNoDiscrepancies)

        banks.entries["y-rainy"] = [.init(id: "r", amount: 14_350)]
        model = await refreshed(banks)
        #expect(model.hasNoDiscrepancies)
        #expect(model.resultTitle == "Reconciled")
    }

    @Test func sentInterestNeverExplainsTheEverydayDifference() {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true, saverInterest: .rows)
        model.pushedLog = ["fake-interest-holiday": Date(), "fake-interest-rainy": Date(), "fake-greengrocer": Date()]
        #expect(model.resultTitle == "All sent")
        #expect(rows(.sent, in: model).count == 3)
        #expect(model.actionGroups.first { $0.id == .sent }?.subtotalCents == 2_055 - 8_420)
        #expect(model.saverBalances.filter { $0.status == .matchesAfterRefresh }.map(\.name) == ["Holiday", "Rainy day"])
    }

    @Test func aChangedLinkOrTheSettingTurnedOffDropsIt() async throws {
        defer { cleanUp() }
        let model = await refreshed(banks())
        model.toggleSelection(for: try #require(interestRow(in: model)))
        var links = model.saverLinks
        links["rainy"] = .ynabAccount(id: "y-other")
        model.setSaverLinks(links)
        #expect(model.interestToEnter.map(\.id) == ["i-holiday"])
        #expect(model.selectedRowIDs == ["i-holiday"])

        model.settings.saverInterest = false
        #expect(model.saveSettings())
        #expect(model.interestToEnter.isEmpty)
        #expect(model.selectedRowIDs.isEmpty)
        model.settings.saverInterest = true
        #expect(model.saveSettings())
        #expect(model.interestToEnter.isEmpty)
    }

    @Test func anotherAccountForgetsIt() async {
        defer { cleanUp() }
        let model = await refreshed(banks())
        model.select(PickerOption(id: "y-other", name: "Other", balanceCents: nil), for: .ynabAccount)
        #expect(model.interestToEnter.isEmpty)
    }

    // MARK: The question and the setting

    @Test func theCardShowsOnceForALinkedSaver() async {
        defer { cleanUp() }
        let banks = banks()
        let model = makeModel(banks, setting: nil)
        #expect(!model.asksAboutSaverInterest)
        await model.refresh()
        #expect(model.asksAboutSaverInterest)

        model.setSaverLinks(["holiday": .notInYNAB])
        #expect(!model.asksAboutSaverInterest)
        model.setSaverLinks(Self.links)
        model.settings.sharedAccount = false
        #expect(model.sharedAccountQuestion != nil)
        #expect(!model.asksAboutSaverInterest)
        model.settings.sharedAccount = true

        banks.log = []
        await model.answerSaverInterestQuestion(turnOn: false)
        #expect(!model.asksAboutSaverInterest)
        #expect(banks.log.isEmpty)
        #expect(makeModel(banks, setting: model.settings.saverInterest).settings.saverInterest == false)
    }

    @Test func turningItOnReadsAtOnce() async {
        defer { cleanUp() }
        let model = makeModel(banks(), setting: nil)
        await model.refresh()
        await model.answerSaverInterestQuestion(turnOn: true)
        #expect(!model.asksAboutSaverInterest)
        #expect(model.interestToEnter.count == 2)
        #expect(defaults.object(forKey: "saverInterest") as? Bool == true)
    }

    @Test func sampleModeNeverAsks() {
        #expect(!ReconcileViewModel.sampleMode().asksAboutSaverInterest)
    }

    @Test func theSettingPersistsAndIsNilFromOlderVersions() {
        defer { cleanUp() }
        // What the previous version saved.
        defaults.set(true, forKey: "sharedAccount")
        defaults.set(true, forKey: "clearSaverSide")
        func load() -> ReconcileViewModel {
            ReconcileViewModel(defaults: defaults, credentials: PreviewCredentialStore(), pushedLogStorage: MemoryPushedLogStorage())
        }
        let model = load()
        #expect(model.settings.saverInterest == nil)
        #expect(model.settings.clearSaverSide == true)
        #expect(model.saveSettings())
        #expect(load().settings.saverInterest == nil)
        for answer in [true, false] {
            model.settings.saverInterest = answer
            #expect(model.saveSettings())
            #expect(load().settings.saverInterest == answer)
        }
    }

    // MARK: Sending

    @Test func theReviewKeepsInterestOutOfTheEverydayAccount() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.up["spending"]?.append(Self.upItem("out", -30_000, "2027-01-05", type: "Transfer", description: "Transfer to Holiday", other: "holiday"))
        let model = await refreshed(banks)
        model.toggleSelection(for: try #require(interestRow(in: model)))
        model.prepareReview()
        var review = try #require(model.review)
        #expect(review.rows.map(\.payee) == ["Holiday interest", "Rainy day interest"])
        #expect(review.rows.map(\.category) == ["Holiday trip", "Emergency fund"])
        #expect(review.everydayMovement == nil)
        #expect(review.saverMovements.map(\.cents) == [620, 1_435])
        #expect(review.prepared.request.transactions.map(\.accountID) == ["y-holiday", "y-rainy"])
        #expect(review.prepared.request.transactions.allSatisfy { $0.payeeName == "Interest" && $0.cleared == "cleared" })

        let others = rows(.add, in: model)
        model.toggleSelection(for: try #require(others.first { $0.id == "out" }))
        model.setCategory(YNABCategory(id: "groceries", name: "Groceries"), for: try #require(others.first { $0.id == "shop" }))
        model.prepareReview()
        review = try #require(model.review)
        // The everyday entries first, then the interest.
        #expect(review.entries.map(\.id) == ["out", "shop", "i-holiday", "i-rainy"])
        #expect(review.prepared.sourceIDs == [["out"], ["shop"], ["i-holiday"], ["i-rainy"]])
        #expect(review.selections.map(\.rowID) == ["out", "shop", "i-holiday", "i-rainy"])
        #expect(review.everydayMovement?.cents == -38_420)
        #expect(review.saverMovements.map(\.id) == ["y-holiday", "y-rainy"])
        #expect(review.saverMovements.map(\.cents) == [30_620, 1_435])
    }

    @Test func aSendEntersItAndReadsTheSameAccountsAgain() async throws {
        defer { cleanUp() }
        let banks = banks()
        let model = try await reviewing(banks, everyday: true)
        await model.confirmSend()
        #expect(banks.posts.count == 1)
        #expect(banks.posts.first?.transactions.map(\.accountID) == ["everyday", "y-holiday", "y-rainy"])
        for id in ["everyday", "y-holiday", "y-rainy"] { #expect(banks.reads(of: id).count == 2) }
        #expect(banks.reads(of: "y-holiday").allSatisfy { $0.contains("since_date=2026-12-25") })
        #expect(banks.reads(of: "everyday").allSatisfy { $0.contains("since_date=2027-01-01") })
        #expect(model.review == nil)
        #expect(model.interestToEnter.isEmpty)
        #expect(rows(.sent, in: model).isEmpty)
        #expect(model.pushedLog.keys.sorted() == ["i-holiday", "i-rainy", "shop"])
    }

    @Test func aReviewWithoutInterestReadsOnlyTheEverydayAccount() async throws {
        defer { cleanUp() }
        let banks = banks()
        let model = await refreshed(banks)
        model.setCategory(
            YNABCategory(id: "groceries", name: "Groceries"),
            for: try #require(rows(.add, in: model).first { $0.id == "shop" })
        )
        model.prepareReview()
        banks.log = []
        await model.confirmSend()
        #expect(banks.posts.count == 1)
        #expect(banks.reads(of: "y-holiday").isEmpty)
        #expect(banks.reads(of: "y-rainy").isEmpty)
        #expect(model.interestToEnter.count == 2)
    }

    @Test(arguments: [(14_350, RemovedRow.Reason.alreadyInYNAB), (14_050, .differentAmount)])
    func interestEnteredMeanwhileIsTakenOut(amount: Int, reason: RemovedRow.Reason) async throws {
        defer { cleanUp() }
        let banks = banks()
        let model = try await reviewing(banks, everyday: true)
        banks.entries["y-rainy"]?.append(.init(id: "other-phone", amount: amount, category: "fund"))
        await model.confirmSend()
        #expect(banks.posts.isEmpty)
        let review = try #require(model.review)
        #expect(review.removed.map(\.row.payee) == ["Rainy day interest"])
        #expect(review.removed.map(\.reason) == [reason])
        #expect(review.rows.map(\.id) == ["shop", "i-holiday"])
        #expect(model.isInterestSelected)

        await model.confirmSend()
        #expect(banks.posts.map(\.transactions.count) == [2])
        #expect(model.review == nil)
    }

    @Test func aFailedSaverCheckSendsNothing() async throws {
        defer { cleanUp() }
        let banks = banks()
        let model = try await reviewing(banks, everyday: true)
        banks.failing = ["/accounts/y-rainy/transactions": 400]
        await model.confirmSend()
        #expect(banks.posts.isEmpty)
        #expect(model.sendResultMessage == ReconcileViewModel.checkFailedMessage)
        #expect(model.review?.rows.count == 3)
    }

    @Test func aClearSuccessWaitsOnceForInterest() async throws {
        defer { cleanUp() }
        let banks = banks()
        let model = try await reviewing(banks)
        // Two Saver accounts, each hidden in the first reading after the send.
        banks.hiddenReads = 2
        await model.confirmSend()
        #expect(banks.reads(of: "y-holiday").count == 3)
        #expect(model.review == nil)
        #expect(rows(.sent, in: model).isEmpty)
    }

    @Test func interestThatNeverShowsIsUnderSent() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.saves = { $0 == 0 }
        let model = try await reviewing(banks)
        await model.confirmSend()
        #expect(model.review == nil)
        #expect(rows(.sent, in: model).map(\.title) == ["Rainy day interest"])
        #expect(model.interestToEnter.isEmpty)
    }

    @Test func anUnclearSendThatArrivedCountsAsSent() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.createStatus = 500
        let model = try await reviewing(banks, everyday: true)
        await model.confirmSend()
        #expect(banks.posts.count == 1)
        #expect(model.review == nil)
        #expect(model.pushedLog.count == 3)
        #expect(model.interestToEnter.isEmpty)
    }

    @Test func afterAnUnclearSendOnlyTheRestIsSent() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.createStatus = 500
        banks.saves = { $0 == 1 }
        let model = try await reviewing(banks, everyday: true)
        await model.confirmSend()
        #expect(model.pushedLog.keys.sorted() == ["i-holiday"])
        #expect(model.review?.rows.map(\.id) == ["shop", "i-rainy"])
        #expect(model.review?.mayHaveBeenSent == true)

        banks.createStatus = 201
        banks.saves = { _ in true }
        await model.confirmSend()
        #expect(banks.posts.map(\.transactions.count) == [3, 2])
        #expect(model.review == nil)
        #expect(model.pushedLog.count == 3)
    }

    @Test func aRefreshFindsInterestThatArrivesLate() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.createStatus = 500
        let model = try await reviewing(banks)
        banks.hiddenReads = 4
        await model.confirmSend()
        #expect(model.sendResultMessage == ReconcileViewModel.notInYNABYetMessage)
        #expect(model.pushedLog.isEmpty)
        model.review = nil
        #expect(banks.hiddenReads == 0)

        await model.refresh()
        #expect(model.pushedLog.keys.sorted() == ["i-holiday", "i-rainy"])
        #expect(model.interestToEnter.isEmpty)
        #expect(banks.posts.count == 1)
    }

    @Test func theNextSendStillLooksForLateInterest() async throws {
        defer { cleanUp() }
        let banks = banks()
        banks.createStatus = 500
        let model = try await reviewing(banks)
        banks.hiddenReads = 4
        await model.confirmSend()
        model.review = nil
        // Only Greengrocer now; the Saver accounts are read for the unresolved send.
        model.toggleSelection(for: try #require(interestRow(in: model)))
        model.setCategory(
            YNABCategory(id: "groceries", name: "Groceries"),
            for: try #require(rows(.add, in: model).first { $0.id == "shop" })
        )
        model.prepareReview()
        banks.createStatus = 201
        await model.confirmSend()
        #expect(banks.posts.map(\.transactions.count) == [2, 1])
        #expect(model.pushedLog.keys.sorted() == ["i-holiday", "i-rainy", "shop"])
        #expect(model.interestToEnter.isEmpty)
    }

    @Test func anEqualEntryInAnotherAccountNeverCountsAsArrived() throws {
        var send = UnresolvedSend(planID: "plan", accountID: "everyday")
        send.add(.init(
            sourceIDs: ["i"],
            transaction: YNABCreateTransaction(
                accountID: "y-holiday", date: try LocalDate(isoDate: "2027-01-01"), amount: 6_200,
                payeeName: "Interest", categoryID: "trip", cleared: "cleared"
            ),
            transferAccountID: nil,
            knownYNABIDs: []
        ))
        let equal = try JSONDecoder().decode(YNABTransaction.self, from: Data(
            #"{"id":"y","date":"2027-01-01","amount":6200,"payee_name":"Interest","category_id":"trip"}"#.utf8
        ))
        #expect(send.takeArrivals(in: ["everyday": [equal], "y-rainy": [equal]]).upIDs.isEmpty)
        #expect(send.entries.count == 1)
        #expect(send.takeArrivals(in: ["y-holiday": [equal]]).upIDs == ["i"])
    }

    /// Notes how many reads there had been when the log was saved.
    nonisolated private final class RecordingLog: PushedLogStorage, @unchecked Sendable {
        let banks: FakeBanks
        private let lock = NSLock()
        private var _reads: [Int] = []
        init(_ banks: FakeBanks) { self.banks = banks }
        var reads: [Int] { lock.withLock { _reads } }
        func load() throws -> [String: Date] { [:] }
        func save(_ entries: [String: Date]) throws {
            let count = banks.reads(of: "y-holiday").count
            lock.withLock { _reads.append(count) }
        }
    }

    @Test func theLogIsSavedBeforeReadingAgain() async throws {
        defer { cleanUp() }
        let banks = banks()
        let log = RecordingLog(banks)
        let model = try await reviewing(banks, log: log)
        await model.confirmSend()
        // Only the check before sending had read it.
        #expect(log.reads == [1])
        #expect(banks.reads(of: "y-holiday").count == 2)
    }

    // MARK: Fixtures

    @Test func theFixtureShowsWhatItSays() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true, saverInterest: .rows)
        #expect(model.resultTitle == "2 to sort")
        #expect(model.interestToEnter.map(\.title) == ["Holiday interest", "Rainy day interest"])
        #expect(model.accountBalances?.differenceCents == -8_420)
        #expect(model.saverBalances.map(\.status) == [.differs(cents: 620), .differs(cents: 1_435), .matches])

        let question = ReconcileViewModel.sharedAccountLaunch(linked: true, saverInterest: .question)
        #expect(question.asksAboutSaverInterest)
        #expect(question.interestToEnter.isEmpty)
        #expect(!ReconcileViewModel.sharedAccountLaunch(linked: true).asksAboutSaverInterest)
    }
}
