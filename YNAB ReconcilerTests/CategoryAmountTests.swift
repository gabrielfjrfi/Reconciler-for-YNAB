import Foundation
import Networking
import Testing
import TransactionKit
@testable import YNAB_Reconciler

/// What each category has left: read at a refresh and around a send, and shown after it (plans 035 and 036).
@MainActor
struct CategoryAmountTests {
    /// Plays Up and YNAB. A category's amount follows what is sent, as in YNAB.
    nonisolated private final class FakeBanks: HTTPTransport, @unchecked Sendable {
        struct State {
            /// In cents, before anything is sent.
            var opening = ["groceries": 35_000, "eating": 6_250]
            /// The categories whose target needs money, before and after a create.
            var underfunded: Set<String> = []
            var underfundedAfterSending: Set<String> = []
            var monthLog: [String] = []
            /// The status of each read of the month, by its position from 1.
            var monthStatus: @Sendable (Int) -> Int = { _ in 200 }
            /// How many reads of the month after a create still miss what was saved.
            var staleMonthReads = 0
            var createStatus = 201
            var saves: @Sendable (Int) -> Bool = { _ in true }
            var posts: [YNABCreateRequest] = []
            var saved: [YNABCreateTransaction] = []
            var pauses = 0
        }

        private let lock = NSLock()
        private var _state = State()
        var state: State {
            get { lock.withLock { _state } }
            set { lock.withLock { _state = newValue } }
        }

        private static func upItem(_ id: String, _ cents: Int, _ day: String, _ other: String? = nil) -> String {
            let relationships = other.map { #","relationships":{"transferAccount":{"data":{"id":"\#($0)"}}}"# } ?? ""
            return #"{"id":"\#(id)","attributes":{"status":"SETTLED","description":"\#(id)","rawText":null,"createdAt":"\#(day)T12:00:00+10:00","amount":{"valueInBaseUnits":\#(cents)}}\#(relationships)}"#
        }

        private static let upItems = [
            upItem("shop", -8_420, "2026-09-14"),
            upItem("cafe", -500, "2026-09-13"),
            upItem("bakery", -1_000, "2026-09-12"),
            upItem("salary", 90_000, "2026-09-11"),
            upItem("move", -30_000, "2026-09-10", "holiday")
        ].joined(separator: ",")

        private static let upAccounts = [("spending", "TRANSACTIONAL"), ("holiday", "SAVER")]
            .map { #"{"id":"\#($0.0)","attributes":{"displayName":"\#($0.0)","accountType":"\#($0.1)","ownershipType":"JOINT","balance":{"valueInBaseUnits":100000}}}"# }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let url = request.url!
            let path = url.path()
            func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
                (Data(body.utf8), HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if url.host() == "api.up.com.au" {
                if path.hasSuffix("/transactions") { return answer(200, #"{"data":[\#(Self.upItems)],"links":{"next":null}}"#) }
                return answer(200, path.hasSuffix("/accounts")
                    ? #"{"data":[\#(Self.upAccounts.joined(separator: ","))],"links":{"next":null}}"#
                    : #"{"data":\#(Self.upAccounts[0])}"#)
            }
            if request.httpMethod == "POST" {
                let sent = try JSONDecoder().decode(YNABCreateRequest.self, from: request.httpBody ?? Data())
                let status = lock.withLock {
                    _state.posts.append(sent)
                    _state.saved += sent.transactions.enumerated().filter { _state.saves($0.offset) }.map(\.element)
                    return _state.createStatus
                }
                let ids = sent.transactions.indices.map { #""new-\#($0)""# }.joined(separator: ",")
                return answer(status, #"{"data":{"transaction_ids":[\#(ids)]}}"#)
            }
            if path.contains("/months/") {
                return lock.withLock {
                    _state.monthLog.append(url.lastPathComponent)
                    let status = _state.monthStatus(_state.monthLog.count)
                    var isStale = false
                    if !_state.posts.isEmpty, _state.staleMonthReads > 0 {
                        _state.staleMonthReads -= 1
                        isStale = true
                    }
                    let underfunded = _state.posts.isEmpty ? _state.underfunded : _state.underfundedAfterSending
                    let items = _state.opening.map { id, cents in
                        let spent = isStale ? 0 : _state.saved.filter { $0.categoryID == id }.reduce(0) { $0 + $1.amount }
                        return #"{"id":"\#(id)","balance":\#(cents * 10 + spent),"goal_under_funded":\#(underfunded.contains(id) ? 15_000 : 0),"goal_snoozed_at":null,"deleted":false}"#
                    }
                    return answer(status, #"{"data":{"month":{"categories":[\#(items.joined(separator: ","))]}}}"#)
                }
            }
            if path.hasSuffix("/transactions") {
                let items = state.saved.enumerated().map { index, entry in
                    let category = entry.categoryID.map { #""category_id":"\#($0)","# } ?? ""
                    let transfer = entry.payeeID == nil ? "" : #""transfer_account_id":"y-holiday","#
                    return #"{"id":"saved-\#(index)","date":"\#(entry.date)","amount":\#(entry.amount),"payee_name":"\#(entry.payeeName ?? "Transfer")",\#(category)\#(transfer)"cleared":"cleared","deleted":false}"#
                }
                return answer(200, #"{"data":{"transactions":[\#(items.joined(separator: ","))]}}"#)
            }
            if path.hasSuffix("/categories") {
                let all = [("groceries", "Groceries"), ("eating", "Eating out")].map { #"{"id":"\#($0.0)","name":"\#($0.1)","internal":false,"hidden":false,"deleted":false}"# }
                return answer(200, #"{"data":{"category_groups":[{"id":"g","name":"G","internal":false,"hidden":false,"deleted":false,"categories":[\#(all.joined(separator: ","))]},{"id":"i","name":"Internal Master Category","internal":true,"hidden":false,"deleted":false,"categories":[{"id":"rta","name":"Inflow: Ready to Assign","internal":true,"hidden":false,"deleted":false}]}]}}"#)
            }
            if path.hasSuffix("/payees") { return answer(200, #"{"data":{"payees":[]}}"#) }
            if path.hasSuffix("/accounts") {
                let accounts = ["everyday", "y-holiday"].map {
                    #"{"id":"\#($0)","name":"\#($0)","type":"savings","closed":false,"deleted":false,"balance":1000000,"on_budget":true,"transfer_payee_id":"payee-\#($0)"}"#
                }
                return answer(200, #"{"data":{"accounts":[\#(accounts.joined(separator: ","))]}}"#)
            }
            return answer(200, #"{"data":{"account":{"balance":1000000}}}"#)
        }
    }

    private let suiteName = "CategoryAmountTests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }
    private func cleanUp() { defaults.removePersistentDomain(forName: suiteName) }

    private func makeModel(_ banks: FakeBanks) -> ReconcileViewModel {
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage(),
            transport: banks,
            confirmOwner: { true },
            pause: { _ in banks.state.pauses += 1 }
        )
        model.upToken = "up-placeholder"
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "everyday"
        model.settings.upAccountID = "spending"
        model.settings.sharedAccount = true
        model.settings.saverInterest = false
        model.settings.clearSaverSide = false
        model.settings.startDate = Calendar.current.date(from: DateComponents(year: 2026, month: 9, day: 1))!
        model.setSaverLinks(["holiday": .ynabAccount(id: "y-holiday")])
        return model
    }

    /// Refreshes, gives each row its category (nil for the transfer) and opens the review.
    private func reviewing(_ banks: FakeBanks, _ choices: [String: String?] = ["shop": "groceries"]) async throws -> ReconcileViewModel {
        let model = makeModel(banks)
        await model.refresh()
        try review(choices, in: model)
        return model
    }

    private func review(_ choices: [String: String?], in model: ReconcileViewModel) throws {
        let rows = model.actionGroups.first { $0.id == .add }?.rows ?? []
        for (id, categoryID) in choices {
            let row = try #require(rows.first { $0.id == id })
            if let categoryID {
                model.setCategory(YNABCategory(id: categoryID, name: categoryID), for: row)
            } else {
                model.toggleSelection(for: row)
            }
        }
        model.prepareReview()
        #expect(model.review?.rows.count == choices.count)
    }

    private static var thisMonth: String {
        String(LocalDate.today.description.prefix(7)) + "-01"
    }

    // MARK: Refresh

    @Test func theMonthAskedForIsTodaysNotTheStartDates() async {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = makeModel(banks)
        await model.refresh()
        #expect(banks.state.monthLog == [Self.thisMonth])
        #expect(model.categoryBalances == [
            "groceries": YNABCategoryBalance(cents: 35_000, isUnderfunded: false),
            "eating": YNABCategoryBalance(cents: 6_250, isUnderfunded: false)
        ])
    }

    @Test func aFailedReadKeepsTheRefreshWithoutAMessage() async {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = makeModel(banks)
        await model.refresh()
        banks.state.monthStatus = { _ in 400 }
        await model.refresh()
        #expect(banks.state.monthLog.count == 2)
        #expect(model.reconciliation != nil)
        #expect(model.reconciledStartDate != nil)
        #expect(model.statusMessage == nil)
        #expect(model.categoryBalances.isEmpty)
    }

    @Test func anotherPlanForgetsTheAmounts() async {
        defer { cleanUp() }
        let model = makeModel(FakeBanks())
        await model.refresh()
        #expect(!model.categoryBalances.isEmpty)
        model.select(PickerOption(id: "other", name: "Other", balanceCents: nil), for: .ynabPlan)
        #expect(model.categoryBalances.isEmpty)
    }

    // MARK: Sending

    @Test func whatItWasComesFromTheCheck() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = try await reviewing(banks)
        // Another phone entered something after the refresh.
        banks.state.opening["groceries"] = 30_000
        await model.confirmSend()
        let result = try #require(model.sendResult)
        #expect(result.title == "1 sent")
        #expect(result.categories == [
            CategoryChange(id: "groceries", name: "Groceries", balance: YNABCategoryBalance(cents: 21_580, isUnderfunded: false), previousCents: 30_000)
        ])
        #expect(banks.state.monthLog == Array(repeating: Self.thisMonth, count: 3))
        #expect(model.categoryBalances["groceries"]?.cents == 21_580)
        #expect(model.sendResultMessage == nil)
    }

    @Test func orFromTheLastRefreshWhenThatReadFails() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        banks.state.monthStatus = { $0 == 2 ? 500 : 200 }
        let model = try await reviewing(banks)
        banks.state.opening["groceries"] = 30_000
        await model.confirmSend()
        #expect(banks.state.posts.count == 1)
        #expect(banks.state.monthLog.count == 3)
        #expect(model.sendResult?.categories.first?.previousCents == 35_000)
        #expect(model.sendResult?.categories.first?.balance.cents == 21_580)
        #expect(model.pushedLog.keys.sorted() == ["shop"])
    }

    @Test(arguments: [400, 401, 404, 500])
    func failedReadsNeverAffectTheSend(status: Int) async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        banks.state.monthStatus = { $0 == 1 ? 200 : status }
        let model = try await reviewing(banks)
        await model.confirmSend()
        #expect(banks.state.posts.count == 1)
        #expect(model.pushedLog.keys.sorted() == ["shop"])
        #expect(model.review == nil)
        #expect(model.sendResult == nil)
        #expect(model.completedSendCount == 1)
        #expect(model.statusMessage == nil)
        #expect(model.sendResultMessage == nil)
        #expect(banks.state.pauses == 0)
    }

    @Test func categoriesShowOnceInTheOrderOfTheReview() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = try await reviewing(banks, [
            "shop": "groceries", "cafe": "eating", "bakery": "groceries", "salary": "rta", "move": nil
        ])
        await model.confirmSend()
        let result = try #require(model.sendResult)
        #expect(result.title == "5 sent")
        #expect(result.categories.map(\.name) == ["Groceries", "Eating out"])
        #expect(result.categories.map(\.balance.cents) == [35_000 - 9_420, 5_750])
    }

    @Test(arguments: [["move": nil], ["salary": "rta"], ["move": nil, "salary": "rta"]] as [[String: String?]])
    func withoutACategoryNothingIsReadAndTheReviewCloses(choices: [String: String?]) async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = try await reviewing(banks, choices)
        await model.confirmSend()
        #expect(banks.state.posts.count == 1)
        // Only the refresh.
        #expect(banks.state.monthLog.count == 1)
        #expect(model.review == nil)
        #expect(model.sendResult == nil)
        #expect(model.completedSendCount == 1)
    }

    @Test func anUnclearSendThatArrivedShowsIt() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        banks.state.createStatus = 500
        let model = try await reviewing(banks)
        await model.confirmSend()
        #expect(banks.state.posts.count == 1)
        #expect(model.sendResult?.categories.map(\.balance.cents) == [26_580])
        #expect(model.sendResult?.categories.map(\.previousCents) == [35_000])
        #expect(model.pushedLog.keys.sorted() == ["shop"])
    }

    @Test func whenOnlySomeArrivedNothingNewIsShown() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        banks.state.createStatus = 500
        banks.state.saves = { $0 == 0 }
        let model = try await reviewing(banks, ["shop": "groceries", "cafe": "eating"])
        await model.confirmSend()
        #expect(model.sendResult == nil)
        #expect(model.review?.rows.map(\.id) == ["cafe"])
        #expect(model.completedSendCount == 0)

        // The rest is a send of its own.
        banks.state.createStatus = 201
        banks.state.saves = { _ in true }
        await model.confirmSend()
        #expect(model.sendResult?.title == "1 sent")
        #expect(model.sendResult?.categories.map(\.id) == ["eating"])
    }

    @Test func aDryRunShowsNothingNew() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = try await reviewing(banks)
        model.settings.dryRun = true
        await model.confirmSend()
        #expect(model.sendResult == nil)
        #expect(model.review != nil)
        #expect(banks.state.posts.isEmpty)
        #expect(banks.state.monthLog.count == 1)
    }

    @Test(arguments: [1, 5])
    func unchangedAmountsAreReadOnceMore(staleReads: Int) async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        banks.state.staleMonthReads = staleReads
        let model = try await reviewing(banks)
        await model.confirmSend()
        // The refresh, the check, and two after the send.
        #expect(banks.state.monthLog.count == 4)
        #expect(banks.state.pauses == 1)
        #expect(model.sendResult?.categories.map(\.balance.cents) == [staleReads == 1 ? 26_580 : 35_000])
    }

    @Test func anotherTargetDoesntCountAsAnotherAmount() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        banks.state.staleMonthReads = 1
        banks.state.underfundedAfterSending = ["groceries"]
        let model = try await reviewing(banks)
        await model.confirmSend()
        #expect(banks.state.monthLog.count == 4)
        #expect(banks.state.pauses == 1)
        #expect(model.sendResult?.categories.map(\.balance) == [YNABCategoryBalance(cents: 26_580, isUnderfunded: true)])
    }

    // MARK: The card

    @Test func theSendIsOverOnceTheCardHasGone() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = try await reviewing(banks)
        await model.confirmSend()
        #expect(model.review != nil)
        #expect(model.completedSendCount == 0)
        // The results behind it are already the new ones.
        #expect(model.actionGroups.first { $0.id == .add }?.rows.contains { $0.id == "shop" } == false)
        #expect(model.selectedRowIDs.isEmpty)

        await model.confirmSend()
        #expect(banks.state.posts.count == 1)

        // As the sheet does: it takes the review away, then says that it has gone.
        model.review = nil
        #expect(model.completedSendCount == 0)
        model.dismissSendResult()
        #expect(model.completedSendCount == 1)
        #expect(model.sendResult == nil)
        model.dismissSendResult()
        #expect(model.completedSendCount == 1)
    }

    @Test func theNextReviewStartsWithoutAnOldResult() async throws {
        defer { cleanUp() }
        let banks = FakeBanks()
        let model = try await reviewing(banks)
        await model.confirmSend()
        try review(["cafe": "eating"], in: model)
        #expect(model.sendResult == nil)
        #expect(model.completedSendCount == 1)
        #expect(model.review?.rows.map(\.id) == ["cafe"])
        await model.confirmSend()
        #expect(banks.state.posts.count == 2)
        #expect(model.sendResult?.categories.map(\.id) == ["eating"])
    }

    @Test func theBarIsWhatIsLeftOfWhatThereWas() {
        /// At the end, or while the row shows another amount.
        func share(_ cents: Int, _ previous: Int?, showing shown: Int? = nil) -> Double? {
            CategoryChange(
                id: "a", name: "A", balance: YNABCategoryBalance(cents: cents, isUnderfunded: false), previousCents: previous
            ).barShare(showing: shown ?? cents)
        }
        #expect(share(7_500, 10_000) == 0.75)
        #expect(share(7_500, 10_000, showing: 10_000) == 1)
        #expect(share(10_000, 10_000) == 1)
        #expect(share(0, 10_000) == 0)
        #expect(share(-1_200, 4_500) == 0)
        // Money in starts at its old share and fills the bar.
        #expect(share(12_000, 10_000) == 1)
        #expect(share(12_000, 10_000, showing: 10_000) == 10.0 / 12)
        #expect(share(5_000, -500, showing: -500) == 0)
        #expect(share(5_000, -500) == 1)
        #expect(share(5_000, nil) == nil)
        #expect(share(-500, 0) == nil)
        #expect(share(-900, -500) == nil)
    }

    @Test func theGrayChipHasWhatChanged() {
        func change(_ cents: Int, _ previous: Int?) -> Int? {
            CategoryChange(
                id: "a", name: "A", balance: YNABCategoryBalance(cents: cents, isUnderfunded: false), previousCents: previous
            ).changeCents
        }
        #expect(change(26_580, 35_000) == -8_420)
        #expect(change(165_000, -15_000) == 180_000)
        #expect(change(4_500, 4_500) == nil)
        #expect(change(4_500, nil) == nil)
    }

    @Test func theLinesSayWhatIsLeftAndWhatItWas() {
        func change(_ cents: Int, _ previous: Int?, isUnderfunded: Bool = false) -> CategoryChange {
            CategoryChange(
                id: "a", name: "Fuel", balance: YNABCategoryBalance(cents: cents, isUnderfunded: isUnderfunded), previousCents: previous
            )
        }
        #expect(change(26_580, 35_000).spokenText == "Fuel, $265.80 left to spend, was $350.00")
        #expect(change(-1_200, 4_500).spokenText == "Fuel, overspent by $12.00, was $45.00")
        #expect(change(4_500, 4_500).spokenText == "Fuel, $45.00 left to spend")
        #expect(change(4_500, nil).spokenText == "Fuel, $45.00 left to spend")
        #expect(change(1_000, -500).spokenText == "Fuel, $10.00 left to spend, was overspent by $5.00")
        #expect(change(2_000, 4_500, isUnderfunded: true).spokenText == "Fuel, $20.00 left to spend, underfunded, was $45.00")
        #expect(change(-1_200, 4_500, isUnderfunded: true).spokenText == "Fuel, overspent by $12.00, was $45.00")
    }

    // MARK: The chip

    @Test(arguments: [
        (-1, false, CategoryAmountState.overspent, "overspent by $0.01"),
        (-1_840, true, .overspent, "overspent by $18.40"),
        (4_500, true, .underfunded, "$45.00 left to spend, underfunded"),
        (0, true, .underfunded, "$0.00 left to spend, underfunded"),
        (0, false, .empty, "$0.00 left to spend"),
        (1, false, .funded, "$0.01 left to spend")
    ])
    func theChipSaysWhatTheAmountMeans(cents: Int, isUnderfunded: Bool, state: CategoryAmountState, spoken: String) {
        let balance = YNABCategoryBalance(cents: cents, isUnderfunded: isUnderfunded)
        #expect(balance.state == state)
        #expect(balance.spokenText == spoken)
    }

    // MARK: Made-up data

    @Test func theFixtureAndSampleModeHaveEveryState() {
        for model in [ReconcileViewModel.sharedAccountLaunch(linked: true), .sharedAccountLaunch(linked: true, saverInterest: .rows), .sampleMode()] {
            let shown = model.categories.flatMap(\.categories).compactMap { model.categoryBalances[$0.id] }
            #expect(shown.count == model.categories.flatMap(\.categories).count)
            #expect(Set(shown.map(\.state)) == Set(CategoryAmountState.allCases))
        }
        #expect(ReconcileViewModel.sharedAccountLaunch(linked: true).categoryBalances["fake-groceries"]
            == YNABCategoryBalance(cents: 35_000, isUnderfunded: false))
        #expect(ReconcileViewModel.sharedAccountLaunch(linked: true).categoryBalances["fake-transport"]
            == YNABCategoryBalance(cents: 4_500, isUnderfunded: true))
        #expect(ReconcileViewModel.sharedAccountLaunch(linked: true, categoryAmountsFail: true).categoryBalances.isEmpty)
    }
}
