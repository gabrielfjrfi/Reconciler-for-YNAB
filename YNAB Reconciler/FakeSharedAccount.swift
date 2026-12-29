import Foundation
import Networking
import TransactionKit

#if DEBUG
extension ReconcileViewModel {
    /// The model behind the `-FixtureSharedAccount` launch argument: a made-up joint Up account
    /// with Savers, on screen from launch. It never touches the network, the Keychain or the real
    /// defaults. Without `linked`, the shared-account question is open and no Saver is linked.
    /// With it (`-FixtureSaverLinks`), Shared account is on, three Savers are linked, Gifts is
    /// "Not in YNAB" and Car is still to link. With `alreadyInYNAB` (`-FixtureAlreadyInYNAB`),
    /// the check before sending finds Greengrocer in YNAB, and Face ID is skipped. With
    /// `coveredPurchase` (`-FixtureCoveredPurchase`), the only rows are a purchase and its cover
    /// from Holiday, there is a category "Holiday trip", Car is "Not in YNAB" too, and Face ID is
    /// skipped. With `twinPurchases` (`-FixtureTwinPurchases`), the only rows are two equal purchases
    /// of the same day, the second of which has the Up id that sorts first; Car and Face ID are as
    /// for `coveredPurchase`. With `sendUnclear` (`-FixtureSendUnclear`), YNAB saves the first send
    /// but answers 500. With `clearFails` (`-FixtureClearFails`), clearing the Saver side of a
    /// transfer always answers 500.
    static func sharedAccountLaunch(
        linked: Bool = false,
        alreadyInYNAB: Bool = false,
        coveredPurchase: Bool = false,
        twinPurchases: Bool = false,
        sendUnclear: Bool = false,
        clearFails: Bool = false
    ) -> ReconcileViewModel {
        let suiteName = "FixtureSharedAccount"
        let defaults = UserDefaults(suiteName: suiteName)!
        // `ContentView.init` can run more than once per launch; wipe only the first time.
        if !didResetSharedAccount {
            didResetSharedAccount = true
            defaults.removePersistentDomain(forName: suiteName)
        }
        let box = FixtureModelBox()
        let skipFaceID: @MainActor () async throws -> Bool = { true }
        let ynab = FakeSharedAccountYNAB(
            accounts: fakeYNABAccounts(coveredPurchase: coveredPurchase, twinPurchases: twinPurchases),
            alreadyInYNAB: alreadyInYNAB,
            firstSendIsUnclear: sendUnclear,
            clearFails: clearFails
        )
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage(),
            transport: ynab,
            authenticator: FakeSetupAuthenticator(),
            tokenRelay: OfflineTokenRelay(),
            confirmOwner: alreadyInYNAB || coveredPurchase || twinPurchases ? skipFaceID : nil,
            fixtureRefresh: { [box] in
                box.model?.installSharedAccount(
                    coveredPurchase: coveredPurchase,
                    twinPurchases: twinPurchases,
                    ynab: ynab
                )
            }
        )
        box.model = model
        model.settings.sharedAccount = linked
        model.settings.startDate = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        model.installSharedAccount(coveredPurchase: coveredPurchase, twinPurchases: twinPurchases)
        // As setup would, so that saving the settings doesn't look like a change of plan.
        let stored = AccountSettingsStore(defaults: defaults)
        stored.ynabPlanID = model.settings.ynabPlanID
        stored.ynabAccountID = model.settings.ynabAccountID
        stored.upAccountID = model.settings.upAccountID
        if linked {
            var links: [String: SaverLink] = [
                "fake-saver-holiday": .ynabAccount(id: "fake-ynab-holiday"),
                "fake-saver-rainy": .ynabAccount(id: "fake-ynab-rainy"),
                "fake-saver-home": .ynabAccount(id: "fake-ynab-home"),
                "fake-saver-gifts": .notInYNAB
            ]
            if coveredPurchase || twinPurchases { links["fake-saver-car"] = .notInYNAB }
            model.setSaverLinks(links)
        } else {
            // An earlier linked launch in this process may have stored its links.
            model.setSaverLinks([:])
        }
        return model
    }

    private static func fakeYNABAccounts(coveredPurchase: Bool, twinPurchases: Bool) -> [YNABAccountSummary] {
        func savings(_ id: String, _ name: String, _ cents: Int) -> YNABAccountSummary {
            YNABAccountSummary(id: id, name: name, type: "savings", balanceCents: cents, onBudget: true, transferPayeeID: "payee-\(id)")
        }
        if twinPurchases {
            // $10.00 more than Up: the two purchases. Every Saver matches.
            return [
                savings("fixture-account", "2Up", 295_055),
                savings("fake-ynab-holiday", "Holiday", 230_000),
                savings("fake-ynab-rainy", "Rainy Day Fund", 486_240),
                savings("fake-ynab-home", "Home deposit", 1_825_000)
            ]
        }
        return [
            savings("fixture-account", "2Up", coveredPurchase ? 294_055 : 147_475),
            savings("fake-ynab-holiday", "Holiday", coveredPurchase ? 230_000 : 200_000),
            savings("fake-ynab-rainy", "Rainy Day Fund", coveredPurchase ? 486_240 : 500_000),
            savings("fake-ynab-home", "Home deposit", 1_825_000)
        ]
    }

    /// Installs the made-up rows, accounts and balances as if a refresh had fetched them. With
    /// `ynab`, YNAB's side is what that fake holds now, including what was sent to it.
    fileprivate func installSharedAccount(coveredPurchase: Bool, twinPurchases: Bool, ynab: FakeSharedAccountYNAB) {
        installSharedAccount(
            coveredPurchase: coveredPurchase,
            twinPurchases: twinPurchases,
            entries: ynab.entries,
            ynabAccounts: ynab.accounts
        )
    }

    func installSharedAccount(
        coveredPurchase: Bool = false,
        twinPurchases: Bool = false,
        entries: [YNABTransaction] = [],
        ynabAccounts: [YNABAccountSummary]? = nil
    ) {
        let rows: [(id: String, description: String, cents: Int, time: String, other: String?)] = coveredPurchase ? [
            ("fake-cover", "Cover from Holiday", 6_240, "2027-01-04T12:02:00", "fake-saver-holiday"),
            ("fake-car-rental", "Car Rental", -6_240, "2027-01-04T12:00:00", nil)
        ] : twinPurchases ? [
            ("fake-cafe-2", "Corner Cafe", -500, "2027-01-04T15:00:00", nil),
            ("fake-cafe-1", "Corner Cafe", -500, "2027-01-04T09:00:00", nil)
        ] : [
            ("fake-alex-in", "Transfer from Alex", 180_000, "2027-01-05T12:00:00", "fake-alex"),
            ("fake-holiday-out", "Transfer to Holiday", -30_000, "2027-01-05T12:00:00", "fake-saver-holiday"),
            ("fake-greengrocer", "Greengrocer", -8_420, "2027-01-04T12:00:00", nil),
            ("fake-rainy-in", "Transfer from Rainy day", 15_000, "2027-01-03T12:00:00", "fake-saver-rainy"),
            ("fake-car-out", "Transfer to Car", -10_000, "2027-01-02T12:00:00", "fake-saver-car")
        ]
        let items = rows.map { row in
            let relationships = row.other.map { #","relationships":{"transferAccount":{"data":{"id":"\#($0)"}}}"# } ?? ""
            return #"{"id":"\#(row.id)","attributes":{"status":"SETTLED","description":"\#(row.description)","rawText":null,"createdAt":"\#(row.time)+11:00","amount":{"valueInBaseUnits":\#(row.cents)}}\#(relationships)}"#
        }
        let upJSON = #"{"data":[\#(items.joined(separator: ","))]}"#
        func saver(_ id: String, _ name: String, _ cents: Int) -> UpAccountSummary {
            UpAccountSummary(id: id, displayName: name, accountType: "SAVER", balanceCents: cents, ownershipType: "JOINT")
        }
        let ynabAccounts = ynabAccounts ?? Self.fakeYNABAccounts(coveredPurchase: coveredPurchase, twinPurchases: twinPurchases)
        settings.upAccountID = "fake-2up-spending"
        accountBalances = AccountBalances(
            upCents: 294_055,
            ynabCents: ynabAccounts.first { $0.id == "fixture-account" }?.balanceCents ?? 0
        )
        // Greengrocer, Car Rental and Corner Cafe have been used before; Alex hasn't, so that row still asks for a category.
        let historyJSON = #"{"data":{"transactions":[{"id":"fake-old-1","date":"2026-12-20","amount":-61500,"payee_name":"Greengrocer","category_id":"fake-groceries","category_name":"Groceries","cleared":"cleared","deleted":false},{"id":"fake-old-2","date":"2026-12-18","amount":-24000,"payee_name":"Corner Bistro","category_id":"fake-eating-out","category_name":"Eating out","cleared":"cleared","deleted":false},{"id":"fake-old-3","date":"2026-12-12","amount":-58000,"payee_name":"Car Rental","category_id":"fake-transport","category_name":"Transport","cleared":"cleared","deleted":false},{"id":"fake-old-4","date":"2026-12-10","amount":-7000,"payee_name":"Corner Cafe","category_id":"fake-eating-out","category_name":"Eating out","cleared":"cleared","deleted":false}]}}"#
        installFixture(
            up: try! JSONDecoder().decode(UpResponse.self, from: Data(upJSON.utf8)).data,
            ynab: entries,
            categories: [
                YNABCategoryGroup(id: "fake-everyday", name: "Everyday", categories: [
                    YNABCategory(id: "fake-groceries", name: "Groceries"),
                    YNABCategory(id: "fake-eating-out", name: "Eating out"),
                    YNABCategory(id: "fake-transport", name: "Transport")
                ] + (coveredPurchase ? [YNABCategory(id: "fake-holiday-trip", name: "Holiday trip")] : [])),
                YNABCategoryGroup(id: "fake-home", name: "Home", categories: [
                    YNABCategory(id: "fake-rent", name: "Rent"),
                    YNABCategory(id: "fake-power", name: "Power")
                ])
            ],
            payees: ["Greengrocer"],
            partnerHandles: "",
            readyToAssign: YNABCategory(id: "fake-ready-to-assign", name: "Ready to Assign"),
            upAccounts: [
                UpAccountSummary(
                    id: "fake-2up-spending",
                    displayName: "2Up Spending",
                    accountType: "TRANSACTIONAL",
                    balanceCents: 294_055,
                    ownershipType: "JOINT"
                ),
                saver("fake-saver-holiday", "Holiday", coveredPurchase ? 223_760 : 230_000),
                saver("fake-saver-rainy", "Rainy day", 486_240),
                saver("fake-saver-home", "Home", 1_825_000),
                saver("fake-saver-car", "Car", 90_000),
                saver("fake-saver-gifts", "Gifts", 12_000)
            ],
            ynabAccounts: ynabAccounts,
            history: try! JSONDecoder().decode(YNABResponse.self, from: Data(historyJSON.utf8))
                .normalizedTransactions().values
        )
    }
}

@MainActor
private var didResetSharedAccount = false

/// Plays YNAB from the check before sending on. It keeps what is sent to it, so later reads
/// return the entries and the balances they lead to.
nonisolated private final class FakeSharedAccountYNAB: HTTPTransport, @unchecked Sendable {
    private struct AccountJSON: Encodable {
        let id: String
        let name: String
        let type: String
        let closed = false
        let deleted = false
        let balance: Int
        let on_budget: Bool
        let transfer_payee_id: String?
    }

    private struct EntryJSON: Encodable {
        let id: String
        let date: String
        let amount: Int
        let payee_name: String
        let category_id: String?
        let transfer_account_id: String?
        let transfer_transaction_id: String?
        let cleared: String
        let deleted = false
        let account_id = "fixture-account"
    }

    private struct CreatedJSON: Encodable {
        let transaction_ids: [String]
        let transactions: [EntryJSON]
    }

    private struct ClearJSON: Decodable {
        struct Entry: Decodable {
            let id: String
            let cleared: String
        }

        let transactions: [Entry]
    }

    private let openingAccounts: [YNABAccountSummary]
    private let lock = NSLock()
    private var saved: [EntryJSON]
    /// The Saver side of each transfer, by id, with its cleared status.
    private var saverSides: [String: String] = [:]
    private var nextSendIsUnclear: Bool
    private let clearFails: Bool

    init(accounts: [YNABAccountSummary], alreadyInYNAB: Bool, firstSendIsUnclear: Bool, clearFails: Bool) {
        openingAccounts = accounts
        nextSendIsUnclear = firstSendIsUnclear
        self.clearFails = clearFails
        saved = alreadyInYNAB ? [EntryJSON(
            id: "fake-ynab-greengrocer",
            date: "2027-01-04",
            amount: -84_200,
            payee_name: "Greengrocer",
            category_id: "fake-groceries",
            transfer_account_id: nil,
            transfer_transaction_id: nil,
            cleared: "cleared"
        )] : []
    }

    /// The balances with everything saved so far. A transfer moves its other account too.
    var accounts: [YNABAccountSummary] {
        let saved = lock.withLock { saved }
        return openingAccounts.map { account in
            let moved = saved.reduce(0) { total, entry in
                if account.id == "fixture-account" { return total + entry.amount }
                return entry.transfer_account_id == account.id ? total - entry.amount : total
            }
            return YNABAccountSummary(
                id: account.id,
                name: account.name,
                type: account.type,
                balanceCents: account.balanceCents + moved / 10,
                onBudget: account.onBudget,
                transferPayeeID: account.transferPayeeID
            )
        }
    }

    var entries: [YNABTransaction] {
        guard let data = try? entriesBody(),
              let response = try? JSONDecoder().decode(YNABResponse.self, from: data) else { return [] }
        return response.normalizedTransactions().values
    }

    private func entriesBody() throws -> Data {
        try JSONEncoder().encode(["data": ["transactions": lock.withLock { saved }]])
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // Long enough to see "Checking YNAB…" and "Sending…".
        try await Task.sleep(for: .seconds(1))
        var status = 200
        let body: Data
        if request.httpMethod == "POST" {
            let sent = try JSONDecoder().decode(YNABCreateRequest.self, from: request.httpBody ?? Data())
            let (created, isUnclear) = save(sent.transactions)
            status = isUnclear ? 500 : 201
            body = try JSONEncoder().encode(["data": created])
        } else if request.httpMethod == "PATCH" {
            let sent = try JSONDecoder().decode(ClearJSON.self, from: request.httpBody ?? Data())
            status = clearFails ? 500 : markSaverSides(sent.transactions) ? 200 : 400
            body = Data("{}".utf8)
        } else if request.url?.path().hasSuffix("/transactions") == true {
            body = try entriesBody()
        } else {
            body = try JSONEncoder().encode(["data": ["accounts": accounts.map {
                AccountJSON(
                    id: $0.id,
                    name: $0.name,
                    type: $0.type,
                    balance: $0.balanceCents * 10,
                    on_budget: $0.onBudget,
                    transfer_payee_id: $0.transferPayeeID
                )
            }]])
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        return (body, response)
    }

    /// Only the Saver side of a transfer can be changed here. False for any other id.
    private func markSaverSides(_ entries: [ClearJSON.Entry]) -> Bool {
        lock.withLock {
            guard entries.allSatisfy({ saverSides[$0.id] != nil }) else { return false }
            for entry in entries {
                saverSides[entry.id] = entry.cleared
            }
            return true
        }
    }

    /// Answers as YNAB does: a transfer's id is twice in `transaction_ids`, and its Saver side
    /// starts uncleared whatever was sent.
    private func save(_ transactions: [YNABCreateTransaction]) -> (created: CreatedJSON, isUnclear: Bool) {
        lock.withLock {
            var ids: [String] = []
            var created: [EntryJSON] = []
            for transaction in transactions {
                let id = "created-\(saved.count)"
                let other = openingAccounts.first {
                    transaction.payeeID != nil && $0.transferPayeeID == transaction.payeeID
                }
                let saverSideID = other.map { _ in "\(id)-saver-side" }
                if let saverSideID { saverSides[saverSideID] = "uncleared" }
                let entry = EntryJSON(
                    id: id,
                    date: transaction.date.description,
                    amount: transaction.amount,
                    payee_name: transaction.payeeName ?? "Transfer : \(other?.name ?? "")",
                    category_id: transaction.categoryID,
                    transfer_account_id: other?.id,
                    transfer_transaction_id: saverSideID,
                    cleared: transaction.cleared
                )
                saved.append(entry)
                created.append(entry)
                ids += other == nil ? [id] : [id, id]
            }
            defer { nextSendIsUnclear = false }
            return (CreatedJSON(transaction_ids: ids, transactions: created), nextSendIsUnclear)
        }
    }
}
#endif
