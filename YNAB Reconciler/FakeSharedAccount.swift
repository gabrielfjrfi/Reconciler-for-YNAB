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
    /// the check before sending finds Greengrocer in YNAB, and Face ID is skipped.
    static func sharedAccountLaunch(linked: Bool = false, alreadyInYNAB: Bool = false) -> ReconcileViewModel {
        let suiteName = "FixtureSharedAccount"
        let defaults = UserDefaults(suiteName: suiteName)!
        // `ContentView.init` can run more than once per launch; wipe only the first time.
        if !didResetSharedAccount {
            didResetSharedAccount = true
            defaults.removePersistentDomain(forName: suiteName)
        }
        let box = FixtureModelBox()
        let skipFaceID: @MainActor () async throws -> Bool = { true }
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage(),
            transport: FakeSharedAccountTransport(alreadyInYNAB: alreadyInYNAB),
            authenticator: FakeSetupAuthenticator(),
            tokenRelay: OfflineTokenRelay(),
            confirmOwner: alreadyInYNAB ? skipFaceID : nil,
            fixtureRefresh: { [box] in box.model?.installSharedAccount() }
        )
        box.model = model
        model.settings.sharedAccount = linked
        model.settings.startDate = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        model.installSharedAccount()
        if linked {
            model.setSaverLinks([
                "fake-saver-holiday": .ynabAccount(id: "fake-ynab-holiday"),
                "fake-saver-rainy": .ynabAccount(id: "fake-ynab-rainy"),
                "fake-saver-home": .ynabAccount(id: "fake-ynab-home"),
                "fake-saver-gifts": .notInYNAB
            ])
        }
        return model
    }

    /// Installs the made-up rows, accounts and balances as if a refresh had fetched them.
    func installSharedAccount() {
        let rows: [(id: String, description: String, cents: Int, day: String, other: String?)] = [
            ("fake-alex-in", "Transfer from Alex", 180_000, "2027-01-05", "fake-alex"),
            ("fake-holiday-out", "Transfer to Holiday", -30_000, "2027-01-05", "fake-saver-holiday"),
            ("fake-greengrocer", "Greengrocer", -8_420, "2027-01-04", nil),
            ("fake-rainy-in", "Transfer from Rainy day", 15_000, "2027-01-03", "fake-saver-rainy"),
            ("fake-car-out", "Transfer to Car", -10_000, "2027-01-02", "fake-saver-car")
        ]
        let items = rows.map { row in
            let relationships = row.other.map { #","relationships":{"transferAccount":{"data":{"id":"\#($0)"}}}"# } ?? ""
            return #"{"id":"\#(row.id)","attributes":{"status":"SETTLED","description":"\#(row.description)","rawText":null,"createdAt":"\#(row.day)T12:00:00+11:00","amount":{"valueInBaseUnits":\#(row.cents)}}\#(relationships)}"#
        }
        let upJSON = #"{"data":[\#(items.joined(separator: ","))]}"#
        func saver(_ id: String, _ name: String, _ cents: Int) -> UpAccountSummary {
            UpAccountSummary(id: id, displayName: name, accountType: "SAVER", balanceCents: cents, ownershipType: "JOINT")
        }
        func savings(_ id: String, _ name: String, _ cents: Int) -> YNABAccountSummary {
            YNABAccountSummary(id: id, name: name, type: "savings", balanceCents: cents, onBudget: true, transferPayeeID: "payee-\(id)")
        }
        settings.upAccountID = "fake-2up-spending"
        accountBalances = AccountBalances(upCents: 294_055, ynabCents: 147_475)
        // Greengrocer has been used before; Alex hasn't, so that row still asks for a category.
        let historyJSON = #"{"data":{"transactions":[{"id":"fake-old-1","date":"2026-12-20","amount":-61500,"payee_name":"Greengrocer","category_id":"fake-groceries","category_name":"Groceries","cleared":"cleared","deleted":false},{"id":"fake-old-2","date":"2026-12-18","amount":-24000,"payee_name":"Corner Bistro","category_id":"fake-eating-out","category_name":"Eating out","cleared":"cleared","deleted":false}]}}"#
        installFixture(
            up: try! JSONDecoder().decode(UpResponse.self, from: Data(upJSON.utf8)).data,
            ynab: [],
            categories: [
                YNABCategoryGroup(id: "fake-everyday", name: "Everyday", categories: [
                    YNABCategory(id: "fake-groceries", name: "Groceries"),
                    YNABCategory(id: "fake-eating-out", name: "Eating out"),
                    YNABCategory(id: "fake-transport", name: "Transport")
                ]),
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
                saver("fake-saver-holiday", "Holiday", 230_000),
                saver("fake-saver-rainy", "Rainy day", 486_240),
                saver("fake-saver-home", "Home", 1_825_000),
                saver("fake-saver-car", "Car", 90_000),
                saver("fake-saver-gifts", "Gifts", 12_000)
            ],
            ynabAccounts: [
                savings("fixture-account", "2Up", 147_475),
                savings("fake-ynab-holiday", "Holiday", 200_000),
                savings("fake-ynab-rainy", "Rainy Day Fund", 500_000),
                savings("fake-ynab-home", "Home deposit", 1_825_000)
            ],
            history: try! JSONDecoder().decode(YNABResponse.self, from: Data(historyJSON.utf8))
                .normalizedTransactions().values
        )
    }
}

@MainActor
private var didResetSharedAccount = false

/// Plays YNAB for the check before sending and for the send itself.
nonisolated private struct FakeSharedAccountTransport: HTTPTransport {
    let alreadyInYNAB: Bool

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // Long enough to see "Checking YNAB…" and "Sending…".
        try await Task.sleep(for: .seconds(1))
        let body: String
        if request.httpMethod == "POST" {
            let sent = try JSONDecoder().decode(YNABCreateRequest.self, from: request.httpBody ?? Data())
            let ids = sent.transactions.indices.map { #""created-\#($0)""# }.joined(separator: ",")
            body = #"{"data":{"transaction_ids":[\#(ids)]}}"#
        } else {
            let greengrocer = #"{"id":"fake-ynab-greengrocer","date":"2027-01-04","amount":-84200,"payee_name":"Greengrocer","category_name":"Groceries","cleared":"cleared","deleted":false}"#
            body = #"{"data":{"transactions":[\#(alreadyInYNAB ? greengrocer : "")]}}"#
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
        return (Data(body.utf8), response)
    }
}
#endif
