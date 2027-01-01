import Foundation
import Networking
import Testing
import TransactionKit
@testable import YNAB_Reconciler

private func account(
    _ id: String,
    _ name: String,
    type: String = "SAVER",
    ownership: String? = "JOINT",
    cents: Int = 0
) -> UpAccountSummary {
    UpAccountSummary(id: id, displayName: name, accountType: type, balanceCents: cents, ownershipType: ownership)
}

private func budgetAccount(
    _ id: String,
    _ name: String,
    cents: Int = 0,
    onBudget: Bool = true,
    payee: Bool = true
) -> YNABAccountSummary {
    YNABAccountSummary(
        id: id,
        name: name,
        type: "savings",
        balanceCents: cents,
        onBudget: onBudget,
        transferPayeeID: payee ? "payee-\(id)" : nil
    )
}

@MainActor
private func rows(_ group: ActionGroup.ID, in model: ReconcileViewModel) -> [ActionRow] {
    model.actionGroups.first { $0.id == group }?.rows ?? []
}

@MainActor
private func addRow(_ id: String, in model: ReconcileViewModel) throws -> ActionRow {
    try #require(rows(.add, in: model).first { $0.id == id })
}

/// The "Shared account" setting and its question (plan 019).
@MainActor
struct SharedAccountTests {
    private let suiteName = "SharedAccountTests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }

    private struct Store: CredentialStore {
        func save(_ value: String, for credential: Credential) throws {}
        func value(for credential: Credential) throws -> String? { nil }
        func remove(_ credential: Credential) throws {}
    }

    private func makeModel() -> ReconcileViewModel {
        ReconcileViewModel(defaults: defaults, credentials: Store(), pushedLogStorage: MemoryPushedLogStorage())
    }

    private func install(_ accounts: [UpAccountSummary], selected: String, in model: ReconcileViewModel) {
        model.settings.upAccountID = selected
        model.installFixture(up: [], ynab: [], categories: [], payees: [], upAccounts: accounts)
    }

    @Test func settingsFromBeforeTheSettingLoadWithItOff() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        defaults.set("Sam Taylor", forKey: "splitPartnerHandles")
        defaults.set(9, forKey: "reconcileTolerance")
        defaults.set("plan", forKey: "ynabPlanID")

        let model = makeModel()

        #expect(!model.settings.sharedAccount)
        #expect(model.settings.partnerHandles == "Sam Taylor")
        #expect(model.settings.tolerance == 9)
        #expect(model.settings.ynabPlanID == "plan")
        #expect(model.saverLinks.isEmpty)
    }

    @Test func theSettingSurvivesARelaunchAndKeepsPartnerHandles() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = makeModel()
        model.settings.partnerHandles = "Sam Taylor"
        model.settings.sharedAccount = true
        #expect(model.saveSettings())

        let relaunched = makeModel()
        #expect(relaunched.settings.sharedAccount)
        #expect(relaunched.settings.partnerHandles == "Sam Taylor")
    }

    @Test func theQuestionFollowsWhatUpSays() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accounts = [
            account("joint", "2Up Spending", type: "TRANSACTIONAL"),
            account("mine", "Spending", type: "TRANSACTIONAL", ownership: "INDIVIDUAL"),
            account("unknown", "Other", type: "TRANSACTIONAL", ownership: nil)
        ]
        let model = makeModel()

        install(accounts, selected: "joint", in: model)
        #expect(model.sharedAccountQuestion == .turnOn(accountName: "2Up Spending"))
        install(accounts, selected: "mine", in: model)
        #expect(model.sharedAccountQuestion == nil)
        install(accounts, selected: "unknown", in: model)
        #expect(model.sharedAccountQuestion == nil)
        install(accounts, selected: "", in: model)
        #expect(model.sharedAccountQuestion == nil)

        model.settings.sharedAccount = true
        install(accounts, selected: "joint", in: model)
        #expect(model.sharedAccountQuestion == nil)
        install(accounts, selected: "mine", in: model)
        #expect(model.sharedAccountQuestion == .turnOff(accountName: "Spending"))
    }

    @Test func onlyAJointAccountIsCalled2Up() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accounts = [
            account("joint", "Everyday", type: "TRANSACTIONAL"),
            account("mine", "2Up lookalike", type: "TRANSACTIONAL", ownership: "INDIVIDUAL"),
            account("unknown", "Other", type: "TRANSACTIONAL", ownership: nil)
        ]
        let model = makeModel()
        #expect(!model.isJointUpAccount)

        // Up's own answer decides, whatever the Shared account setting says.
        for sharedAccount in [false, true] {
            model.settings.sharedAccount = sharedAccount
            install(accounts, selected: "joint", in: model)
            #expect(model.isJointUpAccount)
            for id in ["mine", "unknown", "missing", ""] {
                install(accounts, selected: id, in: model)
                #expect(!model.isJointUpAccount)
            }
        }
    }

    @Test func anAnswerIsRememberedPerAccount() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accounts = [
            account("one", "First", type: "TRANSACTIONAL"),
            account("two", "Second", type: "TRANSACTIONAL")
        ]
        let model = makeModel()
        install(accounts, selected: "one", in: model)
        model.answerSharedAccountQuestion(apply: false)
        #expect(!model.settings.sharedAccount)
        #expect(model.sharedAccountQuestion == nil)

        let relaunched = makeModel()
        install(accounts, selected: "one", in: relaunched)
        #expect(relaunched.sharedAccountQuestion == nil)
        install(accounts, selected: "two", in: relaunched)
        #expect(relaunched.sharedAccountQuestion == .turnOn(accountName: "Second"))
    }

    @Test func changingTheSettingByHandAnswersTheQuestion() {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let accounts = [account("mine", "Spending", type: "TRANSACTIONAL", ownership: "INDIVIDUAL")]
        let model = makeModel()
        install(accounts, selected: "mine", in: model)
        model.settings.sharedAccount = true
        #expect(model.saveSettings())
        #expect(model.sharedAccountQuestion == nil)
    }

    @Test func turningItOnReconcilesAgainWithoutHalves() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let json = #"{"data":[{"id":"buy","attributes":{"status":"SETTLED","description":"Greengrocer","rawText":null,"createdAt":"2027-01-04T12:00:00+11:00","amount":{"valueInBaseUnits":-8000}}},{"id":"in","attributes":{"status":"SETTLED","description":"Alex","rawText":null,"createdAt":"2027-01-05T12:00:00+11:00","amount":{"valueInBaseUnits":4000}}}]}"#
        let model = makeModel()
        model.settings.upAccountID = "joint"
        model.installFixture(
            up: try JSONDecoder().decode(UpResponse.self, from: Data(json.utf8)).data,
            ynab: [],
            categories: [],
            payees: [],
            partnerHandles: "",
            upAccounts: [account("joint", "2Up Spending", type: "TRANSACTIONAL")]
        )
        #expect(rows(.share, in: model).count == 1)

        model.answerSharedAccountQuestion(apply: true)

        #expect(model.settings.sharedAccount)
        #expect(rows(.share, in: model).isEmpty)
        #expect(rows(.add, in: model).count == 2)
        #expect(model.reconciliation?.totals.identityHolds == true)
    }

    /// Before the question is answered and before any Saver is linked.
    @Test func unlinkedSaverMovesAreNeverOfferedAsHalves() {
        let model = ReconcileViewModel.sharedAccountLaunch()
        #expect(rows(.share, in: model).isEmpty)
        #expect(rows(.add, in: model).count == 5)
        #expect(rows(.add, in: model).reduce(0) { $0 + $1.balanceEffectCents } == 146_580)
        #expect(rows(.add, in: model).filter { !$0.isSendable }.count == 3)
        #expect(model.reconciliation?.totals.identityHolds == true)
    }
}

/// Saver moves as transfers (plan 020).
@MainActor
struct SaverLinksTests {
    private var directory: SaverDirectory {
        SaverDirectory(
            upAccountID: "spending",
            ynabAccountID: "2up",
            upAccounts: [
                account("spending", "2Up Spending", type: "TRANSACTIONAL"),
                account("holiday", "Holiday"),
                account("rainy", "Rainy day"),
                account("gifts", "Gifts"),
                account("own-saver", "My saver", ownership: "INDIVIDUAL"),
                account("own", "Spending", type: "TRANSACTIONAL", ownership: "INDIVIDUAL")
            ],
            ynabAccounts: [
                budgetAccount("2up", "2Up"),
                budgetAccount("y-holiday", "Holiday"),
                budgetAccount("y-rainy", "Rainy Day Fund"),
                budgetAccount("y-tracking", "Gifts", onBudget: false),
                budgetAccount("y-odd", "Odd", payee: false)
            ],
            links: ["holiday": .ynabAccount(id: "y-holiday"), "gifts": .notInYNAB]
        )
    }

    @Test func movesAreClassifiedByTheOtherAccount() {
        #expect(directory.move(to: "holiday") == .linked(ynabAccountID: "y-holiday"))
        #expect(directory.move(to: "gifts") == .ordinary)
        #expect(directory.move(to: "rainy") == .unlinkedSaver(name: "Rainy day"))
        // One token can list a person's own accounts too: money from those is income.
        #expect(directory.move(to: "own") == .ordinary)
        #expect(directory.move(to: "own-saver") == .ordinary)
        #expect(directory.move(to: "someone-else") == .ordinary)
        #expect(directory.move(to: nil) == .ordinary)
        #expect(directory.unlinkedSavers.map(\.id) == ["rainy"])
    }

    @Test func allAccountsHasNoSavers() {
        var all = directory
        all.upAccountID = ""
        #expect(all.savers.isEmpty)
        #expect(all.transferLinks.isEmpty)
        #expect(all.move(to: "holiday") == .ordinary)
    }

    @Test(arguments: ["closed", "2up", "y-tracking", "y-odd"])
    func aLinkThatCannotBeUsedCountsAsUnlinked(accountID: String) {
        var changed = directory
        changed.links["holiday"] = .ynabAccount(id: accountID)
        #expect(changed.transferLinks.isEmpty)
        #expect(changed.move(to: "holiday") == .unlinkedSaver(name: "Holiday"))
    }

    @Test func suggestionsNeedOneClearMatch() {
        #expect(directory.suggestions == ["rainy": "y-rainy"])

        var twoAccounts = directory
        twoAccounts.ynabAccounts.append(budgetAccount("y-rainy-2", "Rainy extras"))
        #expect(twoAccounts.suggestions.isEmpty)

        var twoSavers = directory
        twoSavers.upAccounts.append(account("rainy-2", "Rainy extras"))
        #expect(twoSavers.suggestions.isEmpty)
    }

    @Test func linksAreStoredForOnePlan() {
        let suiteName = "SaverLinksTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let store = SaverLinksStore(defaults: defaults)
        #expect(store.load(planID: "plan").isEmpty)

        store.save(directory.links, planID: "plan")
        #expect(store.load(planID: "plan") == directory.links)
        #expect(store.load(planID: "another").isEmpty)

        defaults.set(Data("not json".utf8), forKey: SaverLinksStore.key)
        #expect(store.load(planID: "plan").isEmpty)
    }

    @Test func linkedMovesStartUntickedAndNeedNoCategory() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        #expect(model.selectedRowIDs.isEmpty)
        #expect(!model.canReview)

        let holiday = try addRow("fake-holiday-out", in: model)
        #expect(holiday.transfer == .linked(ynabAccountID: "fake-ynab-holiday", accountName: "Holiday"))
        #expect(holiday.detail == "Transfer")
        #expect(model.isReadyToSend(holiday))
        model.toggleSelection(for: holiday)
        #expect(model.selectedRowIDs == ["fake-holiday-out"])

        let car = try addRow("fake-car-out", in: model)
        #expect(car.transfer == .unlinkedSaver(name: "Car"))
        #expect(!car.isSendable)
        // Giving it a category doesn't make it spending.
        model.setCategory(YNABCategory(id: "fake-groceries", name: "Groceries"), for: car)
        model.toggleSelection(for: car)
        #expect(!model.selectedRowIDs.contains(car.id))

        let alex = try addRow("fake-alex-in", in: model)
        #expect(alex.transfer == nil)
        #expect(!model.isReadyToSend(alex))
    }

    @Test func aTransferKeepsThePersonsChoiceAfterReconcilingAgain() async throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        await model.refresh()
        #expect(model.selectedRowIDs.isEmpty)
        model.toggleSelection(for: try addRow("fake-holiday-out", in: model))
        await model.refresh()
        #expect(model.selectedRowIDs == ["fake-holiday-out"])
        model.toggleSelection(for: try addRow("fake-holiday-out", in: model))
        await model.refresh()
        #expect(model.selectedRowIDs.isEmpty)
    }

    @Test func changingALinkChangesTheRow() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        var links = model.saverLinks
        links["fake-saver-car"] = .ynabAccount(id: "fake-ynab-holiday")
        model.setSaverLinks(links)
        #expect(!model.selectedRowIDs.contains("fake-car-out"))
        model.toggleSelection(for: try addRow("fake-car-out", in: model))
        #expect(model.selectedRowIDs == ["fake-car-out"])

        links["fake-saver-car"] = .notInYNAB
        model.setSaverLinks(links)
        let car = try addRow("fake-car-out", in: model)
        #expect(car.transfer == nil)
        #expect(car.isSendable)
        #expect(!model.selectedRowIDs.contains("fake-car-out"))
    }

    @Test func theReviewNamesTheTransferAndSendsAPayeeID() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        for id in ["fake-holiday-out", "fake-rainy-in"] {
            model.toggleSelection(for: try addRow(id, in: model))
        }
        model.prepareReview()
        let review = try #require(model.review)
        #expect(review.rows.map(\.payee) == ["Transfer to Holiday", "Transfer from Rainy Day Fund"])
        #expect(review.rows.allSatisfy { $0.category == "Transfer, no category" })
        #expect(review.payloadJSON.contains(#""payee_id":"payee-fake-ynab-holiday""#))
        #expect(!review.payloadJSON.contains("payee_name"))
        #expect(!review.payloadJSON.contains("category_id"))
    }

    @Test func suggestionsForTheFixture() {
        let model = ReconcileViewModel.sharedAccountLaunch()
        #expect(model.saverDirectory.suggestions == [
            "fake-saver-holiday": "fake-ynab-holiday",
            "fake-saver-rainy": "fake-ynab-rainy",
            "fake-saver-home": "fake-ynab-home"
        ])
        #expect(model.selectedRowIDs.isEmpty)
    }
}

/// "Ready to Assign" for money coming in (plan 021).
@MainActor
struct ReadyToAssignTests {
    @Test func offeredOnlyForMoneyIn() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        let category = try #require(model.readyToAssign)
        let alex = try addRow("fake-alex-in", in: model)
        let greengrocer = try addRow("fake-greengrocer", in: model)
        let rainy = try addRow("fake-rainy-in", in: model)
        #expect(model.offersReadyToAssign(for: alex))
        #expect(!model.offersReadyToAssign(for: greengrocer))
        #expect(!model.offersReadyToAssign(for: rainy))
        #expect(alex.detail == "Money in")
        #expect(greengrocer.detail == "Ready to enter")
        #expect(model.draft(for: alex).categoryID == nil)

        model.setCategory(category, for: greengrocer)
        #expect(model.draft(for: greengrocer).categoryID == nil)

        model.setCategory(category, for: alex)
        #expect(model.selectedCategory(for: alex) == category)
        model.prepareReview()
        let review = try #require(model.review)
        #expect(review.rows.contains { $0.payee == "Transfer from Alex" && $0.category == "Ready to Assign" })
        #expect(review.payloadJSON.contains(#""category_id":"fake-ready-to-assign""#))
    }
}

/// Up and YNAB balances of each Saver (plan 022).
@MainActor
struct SaverBalanceTests {
    /// One Saver linked to one account, with the given balances and transfers.
    private func status(up: Int, ynab: Int, _ transfers: [(cents: Int, isSent: Bool)] = []) -> SaverBalance.Status? {
        let directory = SaverDirectory(
            upAccountID: "spending",
            ynabAccountID: "2up",
            upAccounts: [account("spending", "2Up", type: "TRANSACTIONAL"), account("saver", "Saver", cents: up)],
            ynabAccounts: [budgetAccount("y", "Saver", cents: ynab)],
            links: ["saver": .ynabAccount(id: "y")]
        )
        return SaverBalances.compare(
            directory: directory,
            transfers: transfers.map { .init(ynabAccountID: "y", cents: $0.cents, isSent: $0.isSent) }
        ).first?.status
    }

    @Test func everyStatus() {
        #expect(status(up: 100, ynab: 100) == .matches)
        // Equal balances need nothing, even with a transfer on screen.
        #expect(status(up: 100, ynab: 100, [(-50, false)]) == .matches)
        // A sent transfer explains it, in either direction.
        #expect(status(up: 150, ynab: 100, [(-50, true)]) == .matchesAfterRefresh)
        #expect(status(up: 50, ynab: 100, [(50, true)]) == .matchesAfterRefresh)
        #expect(status(up: 150, ynab: 100, [(-50, true), (-20, false)]) == .matchesAfterRefresh)
        // The plain Up − YNAB, whatever is still to send or only partly explains it.
        #expect(status(up: 150, ynab: 100) == .differs(cents: 50))
        #expect(status(up: 60, ynab: 100) == .differs(cents: -40))
        #expect(status(up: 150, ynab: 100, [(-50, false)]) == .differs(cents: 50))
        #expect(status(up: 170, ynab: 100, [(-50, false), (-20, true)]) == .differs(cents: 70))
        #expect(status(up: 160, ynab: 100, [(-50, true)]) == .differs(cents: 60))
    }

    @Test func saversSharingAnAccountAreAddedTogether() {
        let directory = SaverDirectory(
            upAccountID: "spending",
            ynabAccountID: "2up",
            upAccounts: [
                account("spending", "2Up", type: "TRANSACTIONAL"),
                account("a", "Car", cents: 30),
                account("b", "Gifts", cents: 70)
            ],
            ynabAccounts: [budgetAccount("y", "Pot", cents: 100)],
            links: ["a": .ynabAccount(id: "y"), "b": .ynabAccount(id: "y")]
        )
        let lines = SaverBalances.compare(directory: directory, transfers: [])
        #expect(lines.map(\.name) == ["Car + Gifts"])
        #expect(lines.map(\.status) == [.matches])
        // One line, but two Savers match.
        #expect(SaverSummary(lines).matchingText == "2 Savers match")
    }

    @Test func matchingSaversShareOneLine() {
        func line(_ id: String, _ status: SaverBalance.Status) -> SaverBalance {
            SaverBalance(id: id, name: id, balances: nil, status: status)
        }
        let good = SaverSummary([line("a", .matches), line("b", .matches)])
        #expect(good.attention.isEmpty)
        #expect(good.matchingText == "2 Savers match")

        let mixed = SaverSummary([line("a", .differs(cents: 5)), line("b", .matchesAfterRefresh), line("c", .matches)])
        #expect(mixed.attention.map(\.id) == ["a", "b"])
        #expect(mixed.matchingText == "1 other matches")
        let two = SaverSummary([line("a", .unlinked), line("b", .matches), line("c", .matches)])
        #expect(two.matchingText == "2 others match")
        #expect(SaverSummary([line("a", .matches)]).matchingText == "1 Saver matches")

        #expect(SaverSummary([line("a", .unlinked)]).matchingText == nil)
        #expect(SaverSummary([]).matchingText == nil)
    }

    @Test func theFixtureShowsEveryKindInOrder() {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        #expect(model.saverBalances.map(\.name) == ["Holiday", "Rainy day", "Car", "Home"])
        #expect(model.saverBalances.map(\.status) == [
            .differs(cents: 30_000), .differs(cents: -13_760), .unlinked, .matches
        ])

        model.settings.upAccountID = ""
        #expect(model.saverBalances.isEmpty)
        #expect(ReconcileViewModel.sampleMode().saverBalances.isEmpty)
    }
}

/// Reading YNAB again just before sending (plan 023).
@MainActor
struct SendCheckTests {
    /// Answers reads with `entries` and creates with `create`; records the creates. What `saves`
    /// lets through is in later reads, with balances that follow, as in YNAB.
    nonisolated private final class FakeYNAB: HTTPTransport, @unchecked Sendable {
        enum Answer { case created, status(Int), failure(any Error), body(String) }

        private let lock = NSLock()
        private var _entries: [String]
        private var _create: Answer
        private var _readFails = false
        private var _posts: [YNABCreateRequest] = []
        private var _patches: [Data] = []
        private var _patchStatus = 200
        private var _namesSaverSides = true
        private var _log: [String] = []
        private var _saves: (Int) -> Bool = { _ in true }
        private var _hiddenReads = 0
        private var _readStatusAfterPost: Int?
        private var _readsAfterPost = 0
        private var saved: [(date: String, amount: Int, payee: String, category: String?, account: String?)] = []

        init(entries: [String] = [], create: Answer = .created) {
            _entries = entries
            _create = create
        }

        var entries: [String] {
            get { lock.withLock { _entries } }
            set { lock.withLock { _entries = newValue } }
        }
        var create: Answer {
            get { lock.withLock { _create } }
            set { lock.withLock { _create = newValue } }
        }
        var readFails: Bool {
            get { lock.withLock { _readFails } }
            set { lock.withLock { _readFails = newValue } }
        }
        var posts: [YNABCreateRequest] { lock.withLock { _posts } }
        /// The method of every request that changes YNAB, and "GET" for each read, in order.
        var methods: [String] { lock.withLock { _log } }
        /// The ids each PATCH asked to clear.
        var clearedIDs: [[String]] {
            get throws {
                try lock.withLock { _patches }.map { body in
                    let json = try #require(try JSONSerialization.jsonObject(with: body) as? [String: [[String: String]]])
                    let entries = try #require(json["transactions"])
                    #expect(json.count == 1)
                    #expect(entries.allSatisfy { $0.keys.sorted() == ["cleared", "id"] && $0["cleared"] == "cleared" })
                    return entries.compactMap { $0["id"] }
                }
            }
        }
        var patchStatus: Int {
            get { lock.withLock { _patchStatus } }
            set { lock.withLock { _patchStatus = newValue } }
        }
        /// False to leave `transfer_transaction_id` out of every answer.
        var namesSaverSides: Bool {
            get { lock.withLock { _namesSaverSides } }
            set { lock.withLock { _namesSaverSides = newValue } }
        }
        /// Which entries of a create YNAB keeps, by position.
        var saves: (Int) -> Bool {
            get { lock.withLock { _saves } }
            set { lock.withLock { _saves = newValue } }
        }
        /// How many reads of the entries after a create still miss what was saved.
        var hiddenReads: Int {
            get { lock.withLock { _hiddenReads } }
            set { lock.withLock { _hiddenReads = newValue } }
        }
        /// The status every read answers once something was posted.
        var readStatusAfterPost: Int? {
            get { lock.withLock { _readStatusAfterPost } }
            set { lock.withLock { _readStatusAfterPost = newValue } }
        }
        var readsAfterPost: Int { lock.withLock { _readsAfterPost } }

        private static let accounts: [(id: String, name: String, balance: Int)] = [
            ("fixture-account", "2Up", 1_474_750),
            ("fake-ynab-holiday", "Holiday", 2_000_000),
            ("fake-ynab-rainy", "Rainy Day Fund", 5_000_000),
            ("fake-ynab-home", "Home deposit", 18_250_000)
        ]

        private func readBody(isEntries: Bool) -> String {
            lock.withLock {
                guard isEntries else {
                    let accounts = Self.accounts.map { account in
                        let moved = saved.reduce(0) { total, entry in
                            if account.id == "fixture-account" { return total + entry.amount }
                            return entry.account == account.id ? total - entry.amount : total
                        }
                        return #"{"id":"\#(account.id)","name":"\#(account.name)","type":"savings","closed":false,"deleted":false,"balance":\#(account.balance + moved),"on_budget":true,"transfer_payee_id":"payee-\#(account.id)"}"#
                    }
                    return #"{"data":{"accounts":[\#(accounts.joined(separator: ","))]}}"#
                }
                var all = _entries
                if !_posts.isEmpty { _readsAfterPost += 1 }
                if !_posts.isEmpty, _hiddenReads > 0 {
                    _hiddenReads -= 1
                } else {
                    all += saved.enumerated().map { index, entry in
                        let side = _namesSaverSides ? #""transfer_transaction_id":"side-\#(index)","# : ""
                        let account = entry.account.map { #""transfer_account_id":"\#($0)",\#(side)"# } ?? ""
                        let category = entry.category.map { #""category_id":"\#($0)","# } ?? ""
                        return #"{"id":"saved-\#(index)","date":"\#(entry.date)","amount":\#(entry.amount),"payee_name":"\#(entry.payee)",\#(category)\#(account)"cleared":"cleared","deleted":false}"#
                    }
                }
                return #"{"data":{"transactions":[\#(all.joined(separator: ","))]}}"#
            }
        }

        /// What only a refresh asks for: Up, whose transactions are the two equal purchases, and
        /// YNAB's categories, payees and balance.
        private func refreshBody(for url: URL) -> String? {
            let path = url.path()
            if url.host() == "api.up.com.au" {
                let account = #"{"id":"fake-2up-spending","attributes":{"displayName":"2Up Spending","accountType":"TRANSACTIONAL","ownershipType":"JOINT","balance":{"valueInBaseUnits":294055}}}"#
                if path.hasSuffix("/transactions") {
                    return #"{"data":[\#(SendCheckTests.cafe("fake-cafe-2")),\#(SendCheckTests.cafe("fake-cafe-1"))],"links":{"next":null}}"#
                }
                return path.hasSuffix("/accounts") ? #"{"data":[\#(account)],"links":{"next":null}}"# : #"{"data":\#(account)}"#
            }
            if path.hasSuffix("/categories") { return #"{"data":{"category_groups":[]}}"# }
            if path.hasSuffix("/payees") { return #"{"data":{"payees":[]}}"# }
            if path.hasSuffix("/accounts/fixture-account") { return #"{"data":{"account":{"balance":0}}}"# }
            return nil
        }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
                (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            lock.withLock { _log.append(request.httpMethod ?? "GET") }
            if request.httpMethod == "PATCH" {
                lock.withLock { _patches.append(request.httpBody ?? Data()) }
                return answer(patchStatus, "{}")
            }
            guard request.httpMethod == "POST" else {
                if readFails { throw URLError(.networkConnectionLost) }
                if let readStatusAfterPost, !posts.isEmpty { return answer(readStatusAfterPost, "{}") }
                if let body = refreshBody(for: request.url!) { return answer(200, body) }
                return answer(200, readBody(isEntries: request.url?.path().hasSuffix("/transactions") == true))
            }
            let sent = try JSONDecoder().decode(YNABCreateRequest.self, from: request.httpBody ?? Data())
            let created = sent.transactions.map { transaction in
                (transaction, Self.accounts.first { "payee-\($0.id)" == transaction.payeeID }?.id)
            }
            let firstIndex = lock.withLock {
                _posts.append(sent)
                let firstIndex = saved.count
                for (index, (transaction, account)) in created.enumerated() where _saves(index) {
                    saved.append((transaction.date.description, transaction.amount, transaction.payeeName ?? "Transfer", transaction.categoryID, account))
                }
                return firstIndex
            }
            switch create {
            case .created:
                // YNAB lists a transfer's id twice.
                let ids = created.enumerated().flatMap { index, entry in
                    Array(repeating: #""new-\#(index)""#, count: entry.1 == nil ? 1 : 2)
                }.joined(separator: ",")
                let details = created.enumerated().map { index, entry in
                    let side = entry.1 != nil && namesSaverSides ? #""side-\#(firstIndex + index)""# : "null"
                    return #"{"id":"new-\#(index)","account_id":"\#(entry.0.accountID)","cleared":"\#(entry.0.cleared)","transfer_transaction_id":\#(side)}"#
                }.joined(separator: ",")
                return answer(201, #"{"data":{"transaction_ids":[\#(ids)],"transactions":[\#(details)]}}"#)
            case let .status(code): return answer(code, "{}")
            case let .failure(error): throw error
            case let .body(text): return answer(201, text)
            }
        }
    }

    private let greengrocer = #"{"id":"y1","date":"2027-01-04","amount":-84200,"payee_name":"Greengrocer","cleared":"cleared","deleted":false}"#
    private let dearerGreengrocer = #"{"id":"y1","date":"2027-01-04","amount":-85200,"payee_name":"Greengrocer","cleared":"cleared","deleted":false}"#
    private let holidayTransfer = #"{"id":"y2","date":"2027-01-05","amount":-300000,"payee_name":"Transfer : Holiday","transfer_account_id":"fake-ynab-holiday","cleared":"cleared","deleted":false}"#

    private let suiteName = "SendCheckTests-\(UUID().uuidString)"
    private var defaults: UserDefaults { UserDefaults(suiteName: suiteName)! }

    /// The shared-account fixture with four rows ticked and the review open.
    private func reviewing(
        _ ynab: FakeYNAB,
        log: (any PushedLogStorage)? = nil,
        clearSaverSide: Bool? = false
    ) throws -> ReconcileViewModel {
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: log ?? MemoryPushedLogStorage(),
            transport: ynab,
            confirmOwner: { true },
            pause: { _ in }
        )
        model.settings.clearSaverSide = clearSaverSide
        model.settings.sharedAccount = true
        model.settings.startDate = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        model.installSharedAccount()
        model.setSaverLinks([
            "fake-saver-holiday": .ynabAccount(id: "fake-ynab-holiday"),
            "fake-saver-rainy": .ynabAccount(id: "fake-ynab-rainy")
        ])
        model.setCategory(try #require(model.readyToAssign), for: try addRow("fake-alex-in", in: model))
        model.setCategory(
            YNABCategory(id: "fake-groceries", name: "Groceries"),
            for: try addRow("fake-greengrocer", in: model)
        )
        for id in ["fake-holiday-out", "fake-rainy-in"] {
            model.toggleSelection(for: try addRow(id, in: model))
        }
        model.prepareReview()
        #expect(model.review?.rows.count == 4)
        return model
    }

    @Test func unchangedYNABSendsOnce() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let model = try reviewing(ynab)
        let request = try #require(model.review?.prepared.request)

        await model.confirmSend()

        #expect(ynab.posts == [request])
        #expect(model.review == nil)
        #expect(model.pushedLog.count == 4)
        #expect(!model.isSending)
        #expect(!model.isCheckingYNAB)
    }

    @Test func anEntryAlreadyThereStopsTheSendUntilConfirmedAgain() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(entries: [greengrocer])
        let model = try reviewing(ynab)
        let before = try #require(model.review)

        await model.confirmSend()

        #expect(ynab.posts.isEmpty)
        #expect(model.pushedLog.isEmpty)
        let after = try #require(model.review)
        #expect(after.id == before.id)
        #expect(after.removed.map(\.row.payee) == ["Greengrocer"])
        #expect(after.removed.map(\.reason) == [.alreadyInYNAB])
        #expect(after.rows.count == 3)

        await model.confirmSend()

        #expect(ynab.posts == [after.prepared.request])
        #expect(model.review == nil)
        #expect(model.pushedLog.keys.sorted() == ["fake-alex-in", "fake-holiday-out", "fake-rainy-in"])
    }

    @Test func aTransferFromTheOtherPhoneIsCaught() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(entries: [holidayTransfer])
        let model = try reviewing(ynab)
        await model.confirmSend()
        #expect(ynab.posts.isEmpty)
        #expect(model.review?.removed.map(\.row.payee) == ["Transfer to Holiday"])
        #expect(model.review?.removed.map(\.reason) == [.alreadyInYNAB])
    }

    @Test func anotherAmountIsADifferentAmount() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(entries: [dearerGreengrocer])
        let model = try reviewing(ynab)
        await model.confirmSend()
        #expect(ynab.posts.isEmpty)
        #expect(model.review?.removed.map(\.reason) == [.differentAmount])
        #expect(rows(.amend, in: model).map(\.id) == ["fake-greengrocer"])
    }

    @Test func nothingLeftKeepsTheReviewOpenWithNothingToSend() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(entries: [greengrocer])
        let model = try reviewing(ynab)
        for id in ["fake-alex-in", "fake-holiday-out", "fake-rainy-in"] {
            model.toggleSelection(for: try addRow(id, in: model))
        }
        model.prepareReview()
        await model.confirmSend()
        #expect(model.review?.rows.isEmpty == true)
        #expect(model.review?.removed.count == 1)
        await model.confirmSend()
        #expect(ynab.posts.isEmpty)
    }

    @Test func aFailedCheckSendsNothing() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        ynab.readFails = true
        let model = try reviewing(ynab)
        await model.confirmSend()
        #expect(ynab.posts.isEmpty)
        #expect(model.sendResultMessage == ReconcileViewModel.checkFailedMessage)
        #expect(model.review?.rows.count == 4)
    }

    @Test func refusedRequestsSayNothingWasSent() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for answer in [
            FakeYNAB.Answer.status(400),
            .failure(URLError(.notConnectedToInternet)),
            .failure(URLError(.cannotFindHost)),
            .failure(URLError(.cannotConnectToHost)),
            .failure(URLError(.dnsLookupFailed))
        ] {
            let ynab = FakeYNAB(create: answer)
            let model = try reviewing(ynab)
            await model.confirmSend()
            #expect(ynab.posts.count == 1)
            #expect(model.sendResultMessage == ReconcileViewModel.nothingSentMessage)
            #expect(ynab.readsAfterPost == 0)
            #expect(model.pushedLog.isEmpty)
        }
    }

    @Test func uncertainResultsNeverSayNothingWasSent() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for answer in [
            FakeYNAB.Answer.status(500),
            .failure(NetworkError.timedOut),
            .failure(URLError(.networkConnectionLost)),
            .body("not json"),
            .body(#"{"data":{"transaction_ids":["only-one"]}}"#)
        ] {
            // YNAB can't be read afterwards, or shows nothing, or shows some of them.
            let unreadable = FakeYNAB(create: answer)
            unreadable.readStatusAfterPost = 404
            var model = try reviewing(unreadable)
            await model.confirmSend()
            #expect(unreadable.posts.count == 1)
            #expect(model.sendResultMessage == ReconcileViewModel.maybeSentMessage)
            #expect(model.pushedLog.isEmpty)
            #expect(model.review?.rows.count == 4)

            let empty = FakeYNAB(create: answer)
            empty.saves = { _ in false }
            model = try reviewing(empty)
            await model.confirmSend()
            #expect(empty.posts.count == 1)
            #expect(empty.readsAfterPost == 2)
            #expect(model.sendResultMessage == ReconcileViewModel.notInYNABYetMessage)
            #expect(model.pushedLog.isEmpty)
            #expect(model.review?.rows.count == 4)
            // The next check fails: the first send is still in doubt.
            empty.readFails = true
            await model.confirmSend()
            #expect(model.sendResultMessage == ReconcileViewModel.maybeSentMessage)

            let some = FakeYNAB(create: answer)
            some.saves = { $0 == 0 }
            model = try reviewing(some)
            await model.confirmSend()
            #expect(some.posts.count == 1)
            #expect(model.sendResultMessage == nil)
            #expect(model.pushedLog.count == 1)
            let review = try #require(model.review)
            #expect(review.rows.count == 3)
            #expect(review.removed.map(\.reason) == [.alreadyInYNAB])
            #expect(!review.noticeText.localizedCaseInsensitiveContains("nothing"))
        }
    }

    @Test func anUnclearAnswerCountsAsSentWhenEverythingArrived() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for hiddenReads in [0, 1] {
            let ynab = FakeYNAB(create: .status(500))
            ynab.hiddenReads = hiddenReads
            let model = try reviewing(ynab)
            await model.confirmSend()
            #expect(ynab.posts.count == 1)
            #expect(ynab.readsAfterPost == hiddenReads + 1)
            #expect(model.review == nil)
            #expect(model.sendResultMessage == nil)
            #expect(model.pushedLog.count == 4)
            #expect(rows(.sent, in: model).isEmpty)
            #expect(model.completedSendCount == 1)
        }
    }

    @Test func afterASomeArrivedAnswerOnlyTheRestIsSent() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.saves = { $0 == 0 }
        let model = try reviewing(ynab)
        await model.confirmSend()
        let rest = try #require(model.review?.prepared.request)
        ynab.create = .created
        ynab.saves = { _ in true }

        await model.confirmSend()

        #expect(ynab.posts.count == 2)
        #expect(ynab.posts.last == rest)
        #expect(rest.transactions.count == 3)
        #expect(model.review == nil)
    }

    @Test func aSendThatLeavesEntriesShowsTheNewBalancesAndRows() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let model = try reviewing(ynab)
        for id in ["fake-alex-in", "fake-holiday-out", "fake-rainy-in"] {
            model.toggleSelection(for: try addRow(id, in: model))
        }
        model.prepareReview()
        let refreshed = model.lastRefreshDate

        await model.confirmSend()

        #expect(model.review == nil)
        #expect(model.completedSendCount == 1)
        #expect(model.accountBalances == AccountBalances(upCents: 294_055, ynabCents: 139_055))
        #expect(rows(.add, in: model).map(\.id).sorted() == ["fake-alex-in", "fake-car-out", "fake-holiday-out", "fake-rainy-in"])
        #expect(rows(.sent, in: model).isEmpty)
        #expect(model.pushedLog.keys.sorted() == ["fake-greengrocer"])
        #expect(model.lastRefreshDate == refreshed)
        #expect(!model.hasNoDiscrepancies)
    }

    @Test func aClearSuccessInstallsTheSaverBalancesToo() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let model = try reviewing(FakeYNAB())
        await model.confirmSend()
        let holiday = try #require(model.saverBalances.first { $0.name == "Holiday" })
        #expect(holiday.balances == AccountBalances(upCents: 230_000, ynabCents: 230_000))
        #expect(holiday.status == .matches)
        #expect(rows(.add, in: model).map(\.id) == ["fake-car-out"])
    }

    @Test func aClearSuccessWaitsOnceForWhatIsNotThereYet() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let late = FakeYNAB()
        late.hiddenReads = 1
        var model = try reviewing(late)
        await model.confirmSend()
        #expect(late.posts.count == 1)
        #expect(late.readsAfterPost == 2)
        #expect(model.review == nil)
        #expect(rows(.sent, in: model).isEmpty)

        // One entry never shows: what arrived is installed and the rest is under "Sent".
        let partial = FakeYNAB()
        partial.saves = { $0 != 0 }
        model = try reviewing(partial)
        let missing = try #require(model.review?.entries.first?.id)
        await model.confirmSend()
        #expect(partial.posts.count == 1)
        #expect(partial.readsAfterPost == 2)
        #expect(model.review == nil)
        #expect(model.pushedLog.count == 4)
        #expect(rows(.sent, in: model).map(\.id) == [missing])
    }

    /// The log a clear success is written to, and what YNAB had been asked by then.
    nonisolated private final class RecordingLog: PushedLogStorage, @unchecked Sendable {
        let ynab: FakeYNAB
        private let lock = NSLock()
        private var _readsWhenSaved: [Int] = []
        init(ynab: FakeYNAB) { self.ynab = ynab }
        var readsWhenSaved: [Int] { lock.withLock { _readsWhenSaved } }
        func load() throws -> [String: Date] { [:] }
        func save(_ entries: [String: Date]) throws {
            let reads = ynab.readsAfterPost
            lock.withLock { _readsWhenSaved.append(reads) }
        }
    }

    @Test(arguments: [401, 404])
    func aFailedReadNeverHidesAClearSuccess(status: Int) async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        ynab.readStatusAfterPost = status
        let model = try reviewing(ynab)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(model.review == nil)
        #expect(model.sendResultMessage == nil)
        #expect(model.statusMessage == nil)
        #expect(!model.showsYNABSignInPrompt)
        #expect(model.pushedLog.count == 4)
        #expect(rows(.sent, in: model).count == 4)
        #expect(model.completedSendCount == 1)
    }

    @Test func theLogIsSavedBeforeReadingAgain() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let log = RecordingLog(ynab: ynab)
        let model = try reviewing(ynab, log: log)
        await model.confirmSend()
        #expect(log.readsWhenSaved == [0])
        #expect(ynab.readsAfterPost == 1)
    }

    @Test func afterATimeoutThatYNABSavedNothingIsSentTwice() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .failure(NetworkError.timedOut))
        ynab.saves = { _ in false }
        let model = try reviewing(ynab)
        await model.confirmSend()
        ynab.entries = [
            greengrocer,
            holidayTransfer,
            #"{"id":"y3","date":"2027-01-03","amount":150000,"payee_name":"Transfer : Rainy Day Fund","transfer_account_id":"fake-ynab-rainy","cleared":"cleared","deleted":false}"#,
            #"{"id":"y4","date":"2027-01-05","amount":1800000,"payee_name":"Transfer from Alex","cleared":"cleared","deleted":false}"#
        ]
        ynab.create = .created

        // The check can fail too, and then the first send is still in doubt.
        ynab.readFails = true
        await model.confirmSend()
        #expect(model.sendResultMessage == ReconcileViewModel.maybeSentMessage)

        ynab.readFails = false
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(model.review?.rows.isEmpty == true)
        #expect(model.review?.removed.count == 4)
        #expect(model.review?.noticeText.contains("Nothing") == false)
    }

    // MARK: The Saver side of a transfer (plan 032)

    /// The Saver sides of the two transfers in `reviewing`, by their place in the request.
    private func saverSides(in ynab: FakeYNAB) throws -> [String] {
        try #require(ynab.posts.first).transactions.enumerated()
            .filter { $0.element.payeeID != nil }
            .map { "side-\($0.offset)" }
    }

    @Test func aClearSuccessClearsOnlyTheSaverSidesJustMade() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let model = try reviewing(ynab, clearSaverSide: true)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        let sides = try saverSides(in: ynab)
        #expect(sides.count == 2)
        #expect(try ynab.clearedIDs == [sides])
        // After the create, before YNAB is read again.
        #expect(ynab.methods.prefix(5) == ["GET", "GET", "POST", "PATCH", "GET"])
        #expect(model.review == nil)
        #expect(model.statusMessage == nil)
        #expect(model.pushedLog.count == 4)
    }

    @Test func theLogIsSavedBeforeClearing() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let log = MethodsLog(ynab: ynab)
        let model = try reviewing(ynab, log: log, clearSaverSide: true)
        await model.confirmSend()
        #expect(log.methodsWhenSaved == [["GET", "GET", "POST"]])
        #expect(try ynab.clearedIDs.count == 1)
    }

    nonisolated private final class MethodsLog: PushedLogStorage, @unchecked Sendable {
        let ynab: FakeYNAB
        private let lock = NSLock()
        private var _methodsWhenSaved: [[String]] = []
        init(ynab: FakeYNAB) { self.ynab = ynab }
        var methodsWhenSaved: [[String]] { lock.withLock { _methodsWhenSaved } }
        func load() throws -> [String: Date] { [:] }
        func save(_ entries: [String: Date]) throws {
            let methods = ynab.methods
            lock.withLock { _methodsWhenSaved.append(methods) }
        }
    }

    @Test func leavingThemUnclearedSendsNoPatch() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let model = try reviewing(ynab, clearSaverSide: false)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(!ynab.methods.contains("PATCH"))
        #expect(model.review == nil)
    }

    @Test func aPurchaseNeitherAsksNorClears() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for answer in [nil, true] as [Bool?] {
            let ynab = FakeYNAB()
            let model = try reviewingCafes(ynab: ynab)
            model.settings.clearSaverSide = answer
            await model.confirmSend()
            #expect(!model.isAskingAboutSaverSide)
            #expect(ynab.posts.count == 1)
            #expect(!ynab.methods.contains("PATCH"))
        }
    }

    /// Replaces the fixture's Up transactions by one pending transfer to Holiday.
    private func reviewingPendingTransfer(_ ynab: FakeYNAB, clearSaverSide: Bool?) throws -> ReconcileViewModel {
        let model = try reviewing(ynab, clearSaverSide: clearSaverSide)
        model.review = nil
        model.settings.heldStatus = "uncleared"
        let upJSON = #"{"data":[{"id":"pending","attributes":{"status":"HELD","description":"Transfer to Holiday","rawText":null,"createdAt":"2027-01-05T12:00:00+11:00","amount":{"valueInBaseUnits":-30000}},"relationships":{"transferAccount":{"data":{"id":"fake-saver-holiday"}}}}]}"#
        model.installFixture(
            up: try JSONDecoder().decode(UpResponse.self, from: Data(upJSON.utf8)).data,
            ynab: [],
            categories: model.categories,
            payees: [],
            partnerHandles: "",
            upAccounts: model.upAccounts,
            ynabAccounts: model.ynabAccounts
        )
        model.settings.heldStatus = "uncleared"
        model.setSaverLinks(model.saverLinks)
        model.toggleSelection(for: try addRow("pending", in: model))
        model.prepareReview()
        #expect(model.review?.prepared.request.transactions.map(\.cleared) == ["uncleared"])
        return model
    }

    @Test func aTransferSentAsUnclearedStaysSoOnBothSides() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        for answer in [nil, true, false] as [Bool?] {
            let ynab = FakeYNAB()
            let model = try reviewingPendingTransfer(ynab, clearSaverSide: answer)
            let review = try #require(model.review)
            #expect(!model.leavesSaverSideUncleared(review))
            await model.confirmSend()
            #expect(!model.isAskingAboutSaverSide)
            #expect(ynab.posts.count == 1)
            #expect(!ynab.methods.contains("PATCH"))
        }
    }

    /// A 5xx ends the same way, but only after the pauses between its retries.
    @Test(arguments: [400, 401, 404])
    func aFailedClearIsStillASuccessfulSend(status: Int) async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        ynab.patchStatus = status
        let model = try reviewing(ynab, clearSaverSide: true)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(ynab.methods.contains("PATCH"))
        #expect(model.review == nil)
        #expect(model.sendResultMessage == nil)
        #expect(model.statusMessage == ReconcileViewModel.saverSideNotClearedMessage)
        #expect(!model.showsYNABSignInPrompt)
        #expect(model.pushedLog.count == 4)
        #expect(model.completedSendCount == 1)
    }

    @Test func aSaverSideThatIsNotNamedIsReported() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        ynab.namesSaverSides = false
        let model = try reviewing(ynab, clearSaverSide: true)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(!ynab.methods.contains("PATCH"))
        #expect(model.review == nil)
        #expect(model.statusMessage == ReconcileViewModel.saverSideNotClearedMessage)
    }

    @Test(arguments: [0, 1])
    func anUnclearSendThatArrivedIsClearedToo(hiddenReads: Int) async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = hiddenReads
        let model = try reviewing(ynab, clearSaverSide: true)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(try ynab.clearedIDs.map { $0.sorted() } == [try saverSides(in: ynab)])
        #expect(model.review == nil)
        #expect(model.statusMessage == nil)
    }

    @Test func aLateTransferIsClearedByTheNextSend() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = 2
        let model = try reviewing(ynab, clearSaverSide: true)
        await model.confirmSend()
        #expect(!ynab.methods.contains("PATCH"))

        await model.confirmSend()

        #expect(ynab.posts.count == 1)
        #expect(try ynab.clearedIDs.map { $0.sorted() } == [try saverSides(in: ynab)])
        #expect(model.review?.rows.isEmpty == true)
        #expect(model.pushedLog.count == 4)
    }

    @Test func aRefreshThatFindsALateTransferOnlyReads() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = 2
        let model = try reviewing(ynab, clearSaverSide: true)
        model.upToken = "up-placeholder"
        await model.confirmSend()
        #expect(model.pushedLog.isEmpty)
        model.review = nil

        await model.refresh()

        #expect(model.lastRefreshDate != nil)
        #expect(model.pushedLog.count == 4)
        #expect(ynab.posts.count == 1)
        #expect(!ynab.methods.contains("PATCH"))
    }

    @Test(arguments: [true, false])
    func theFirstSendAsksOnceAndKeepsTheAnswer(clear: Bool) async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let model = try reviewing(ynab, clearSaverSide: nil)
        let review = try #require(model.review)
        #expect(!model.leavesSaverSideUncleared(review))

        await model.confirmSend()
        #expect(model.isAskingAboutSaverSide)
        #expect(ynab.methods.isEmpty)
        #expect(!model.isSending)
        #expect(model.review == review)

        model.answerSaverSideQuestion(clear: clear)
        #expect(!model.isAskingAboutSaverSide)
        #expect(model.leavesSaverSideUncleared(review) == !clear)
        await model.confirmSend()
        #expect(!model.isAskingAboutSaverSide)
        #expect(ynab.posts.count == 1)
        #expect(ynab.methods.contains("PATCH") == clear)
        #expect(model.review == nil)

        let next = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage()
        )
        #expect(next.settings.clearSaverSide == clear)
    }

    @Test func aDryRunNeverAsks() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let model = try reviewing(ynab, clearSaverSide: nil)
        model.settings.dryRun = true
        await model.confirmSend()
        #expect(!model.isAskingAboutSaverSide)
        #expect(ynab.methods.isEmpty)
    }

    // MARK: Equal purchases on one day (plan 030)

    /// An Up purchase of -$5.00 at Corner Cafe.
    nonisolated private static func cafe(_ id: String) -> String {
        #"{"id":"\#(id)","attributes":{"status":"SETTLED","description":"Corner Cafe","rawText":null,"createdAt":"2027-01-04T12:00:00+11:00","amount":{"valueInBaseUnits":-500}}}"#
    }

    /// Only equal purchases at Corner Cafe, with `sending` ticked and the review open.
    private func reviewingCafes(
        _ ids: [String] = ["fake-cafe-2", "fake-cafe-1"],
        sending: Set<String> = ["fake-cafe-2"],
        ynab: FakeYNAB,
        log: (any PushedLogStorage)? = nil
    ) throws -> ReconcileViewModel {
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: log ?? MemoryPushedLogStorage(),
            transport: ynab,
            confirmOwner: { true },
            pause: { _ in }
        )
        model.upToken = "up-placeholder"
        model.settings.sharedAccount = true
        model.settings.startDate = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        model.installSharedAccount(twinPurchases: true)
        let upJSON = #"{"data":[\#(ids.map(Self.cafe).joined(separator: ","))]}"#
        model.installFixture(
            up: try JSONDecoder().decode(UpResponse.self, from: Data(upJSON.utf8)).data,
            ynab: [],
            categories: model.categories,
            payees: [],
            partnerHandles: "",
            upAccounts: model.upAccounts,
            ynabAccounts: model.ynabAccounts
        )
        try review(sending, in: model)
        return model
    }

    private func review(_ ids: Set<String>, in model: ReconcileViewModel) throws {
        for id in ids {
            model.setCategory(
                YNABCategory(id: "fake-eating-out", name: "Eating out"),
                for: try addRow(id, in: model)
            )
        }
        model.prepareReview()
        #expect(model.review?.rows.count == ids.count)
    }

    private func toEnter(in model: ReconcileViewModel) -> [String] {
        rows(.add, in: model).map(\.id).sorted()
    }

    private let cafeEntry = #"{"id":"y-cafe","date":"2027-01-04","amount":-5000,"payee_name":"Corner Cafe","category_id":"fake-eating-out","cleared":"cleared","deleted":false}"#

    @Test func aClearSuccessLeavesTheOtherEqualPurchaseToEnter() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB()
        let model = try reviewingCafes(ynab: ynab)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(model.review == nil)
        #expect(model.reconciliation?.matched.map(\.upID) == ["fake-cafe-2"])
        #expect(toEnter(in: model) == ["fake-cafe-1"])
        #expect(rows(.sent, in: model).isEmpty)

        try review(["fake-cafe-1"], in: model)
        await model.confirmSend()
        #expect(ynab.posts.count == 2)
        #expect(model.reconciliation?.matched.count == 2)
        #expect(toEnter(in: model).isEmpty)
    }

    @Test(arguments: [0, 1])
    func anUnclearSendOfOneOfTwoCountsAsSentOnceItArrives(hiddenReads: Int) async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = hiddenReads
        let model = try reviewingCafes(ynab: ynab)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(model.review == nil)
        #expect(model.sendResultMessage == nil)
        #expect(model.pushedLog.keys.sorted() == ["fake-cafe-2"])
        #expect(toEnter(in: model) == ["fake-cafe-1"])
    }

    @Test func aLateArrivalIsFoundByTheNextSend() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = 2
        let model = try reviewingCafes(ynab: ynab)
        await model.confirmSend()
        #expect(model.sendResultMessage == ReconcileViewModel.notInYNABYetMessage)
        #expect(model.pushedLog.isEmpty)

        await model.confirmSend()

        #expect(ynab.posts.count == 1)
        #expect(model.pushedLog.keys.sorted() == ["fake-cafe-2"])
        let review = try #require(model.review)
        #expect(review.rows.isEmpty)
        #expect(review.removed.map(\.reason) == [.alreadyInYNAB])
        #expect(toEnter(in: model) == ["fake-cafe-1"])
    }

    @Test func aLateArrivalIsFoundBeforeSendingTheOtherOne() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = 2
        let model = try reviewingCafes(ynab: ynab)
        await model.confirmSend()
        model.review = nil
        model.toggleSelection(for: try addRow("fake-cafe-2", in: model))
        ynab.create = .created
        try review(["fake-cafe-1"], in: model)

        await model.confirmSend()

        #expect(ynab.posts.count == 2)
        #expect(model.pushedLog.keys.sorted() == ["fake-cafe-1", "fake-cafe-2"])
        #expect(model.reconciliation?.matched.count == 2)
    }

    @Test func aLateArrivalIsFoundByARefresh() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = 2
        let model = try reviewingCafes(ynab: ynab)
        await model.confirmSend()
        #expect(model.pushedLog.isEmpty)
        model.review = nil

        await model.refresh()

        #expect(model.lastRefreshDate != nil)
        #expect(model.statusMessage == nil)
        #expect(ynab.posts.count == 1)
        #expect(model.pushedLog.keys.sorted() == ["fake-cafe-2"])
        #expect(model.reconciliation?.matched.map(\.upID) == ["fake-cafe-2"])
        #expect(toEnter(in: model) == ["fake-cafe-1"])
    }

    @Test func anEqualEntryFromBeforeNeverCountsAsArrived() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        // fake-cafe-1 was entered by hand, so only fake-cafe-2 is left to send.
        let ynab = FakeYNAB(entries: [cafeEntry], create: .status(500))
        ynab.saves = { _ in false }
        let model = try reviewingCafes(ynab: ynab)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(model.sendResultMessage == ReconcileViewModel.notInYNABYetMessage)
        #expect(model.pushedLog.isEmpty)

        // Nor at the next attempt, which sends again and works.
        ynab.saves = { _ in true }
        await model.confirmSend()
        #expect(ynab.posts.count == 2)
        #expect(model.pushedLog.keys.sorted() == ["fake-cafe-2"])
        #expect(model.review == nil)
        #expect(model.reconciliation?.matched.count == 2)
    }

    @Test func ofThreeEqualOnesOnlyTheOneThatArrivedIsLogged() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.saves = { $0 == 0 }
        let model = try reviewingCafes(["z", "y", "x", "a-unsent"], sending: ["x", "y", "z"], ynab: ynab)
        await model.confirmSend()
        #expect(ynab.posts.count == 1)
        #expect(model.pushedLog.count == 1)
        #expect(model.review?.rows.count == 2)
        #expect(model.review?.removed.map(\.reason) == [.alreadyInYNAB])
        #expect(toEnter(in: model).count == 3)

        // The entry that arrived is never taken for one of the other two.
        ynab.create = .created
        ynab.saves = { _ in true }
        await model.confirmSend()
        #expect(ynab.posts.map(\.transactions.count) == [3, 2])
        #expect(model.pushedLog.keys.sorted() == ["x", "y", "z"])
        #expect(toEnter(in: model) == ["a-unsent"])
    }

    /// Reads what the previous version wrote, from a folder of its own.
    nonisolated private final class TemporaryFiles: FileManager, @unchecked Sendable {
        let folder = URL.temporaryDirectory.appending(path: "PushedLog-\(UUID().uuidString)")
        override func url(
            for directory: FileManager.SearchPathDirectory,
            in domain: FileManager.SearchPathDomainMask,
            appropriateFor url: URL?,
            create shouldCreate: Bool
        ) throws -> URL { folder }
    }

    @Test func aLogFromThePreviousVersionDecidesBetweenEqualPurchases() throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let files = TemporaryFiles()
        defer { try? FileManager.default.removeItem(at: files.folder) }
        let storage = try DiskPushedLogStorage(fileManager: files)
        try Data(#"{"fake-cafe-2" : "2026-12-28T09:00:00Z"}"#.utf8)
            .write(to: files.folder.appending(path: "ynab-pushed.json"))

        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: storage
        )
        #expect(!model.pushedLogNeedsReset)
        #expect(model.pushedLog.keys.sorted() == ["fake-cafe-2"])
        model.settings.sharedAccount = true
        let entries = try JSONDecoder().decode(
            YNABResponse.self,
            from: Data(#"{"data":{"transactions":[\#(cafeEntry)]}}"#.utf8)
        ).normalizedTransactions().values
        model.installSharedAccount(twinPurchases: true, entries: entries)
        #expect(model.reconciliation?.matched.map(\.upID) == ["fake-cafe-2"])
        #expect(toEnter(in: model) == ["fake-cafe-1"])
    }

    @Test func anotherPlanForgetsTheUnclearSend() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .status(500))
        ynab.hiddenReads = 2
        let model = try reviewingCafes(ynab: ynab)
        await model.confirmSend()
        model.review = nil
        model.select(PickerOption(id: "other", name: "Other", balanceCents: nil), for: .ynabPlan)
        model.settings.ynabPlanID = "fixture-plan"
        model.settings.ynabAccountID = "fixture-account"

        await model.refresh()

        #expect(model.lastRefreshDate != nil)
        #expect(model.pushedLog.isEmpty)
    }
}

/// Which YNAB entries count as arrived after an unclear answer (plan 030).
struct UnresolvedSendTests {
    private func entry(_ upID: String, payee: String, known: Set<String> = []) throws -> UnresolvedSend.Entry {
        .init(
            sourceIDs: [upID],
            transaction: YNABCreateTransaction(
                accountID: "account",
                date: try LocalDate(isoDate: "2027-01-04"),
                amount: -5_000,
                payeeName: payee,
                categoryID: "food",
                cleared: "cleared"
            ),
            transferAccountID: nil,
            knownYNABIDs: known
        )
    }

    private func found(_ id: String, payee: String = "Cafe", _ fields: String = #""category_id":"food""#, date: String = "2027-01-04", amount: Int = -5_000) throws -> YNABTransaction {
        try JSONDecoder().decode(YNABTransaction.self, from: Data(
            #"{"id":"\#(id)","date":"\#(date)","amount":\#(amount),"payee_name":"\#(payee)",\#(fields),"cleared":"cleared","deleted":false}"#.utf8
        ))
    }

    private func send(_ entries: UnresolvedSend.Entry...) -> UnresolvedSend {
        var send = UnresolvedSend(planID: "plan", accountID: "account")
        entries.forEach { send.add($0) }
        return send
    }

    @Test func anEqualPayeeGoesFirst() throws {
        var send = send(try entry("cafe", payee: "Cafe"), try entry("bakery", payee: "Bakery"))
        #expect(send.takeArrivals(in: ["account": [try found("y1", payee: "Bakery")]]).upIDs == ["bakery"])
        // The same entry isn't counted again; a renamed payee still counts.
        #expect(send.takeArrivals(in: ["account": [try found("y1", payee: "Bakery")]]).upIDs.isEmpty)
        #expect(send.takeArrivals(in: ["account": [try found("y2", payee: "Renamed")]]).upIDs == ["cafe"])
        #expect(send.entries.isEmpty)
    }

    @Test func anythingElseIsNotIt() throws {
        var send = send(try entry("cafe", payee: "Cafe", known: ["before"]))
        #expect(send.takeArrivals(in: ["account": [
            try found("before"),
            try found("day", date: "2027-01-05"),
            try found("amount", amount: -5_010),
            try found("category", #""category_id":"rent""#),
            try found("none", #""category_id":null"#)
        ]]).upIDs.isEmpty)
        #expect(send.entries.count == 1)
    }

    @Test func aRepeatedAttemptKeepsWhatWasThereBeforeTheFirst() throws {
        var send = send(try entry("cafe", payee: "Cafe"), try entry("cafe", payee: "Cafe", known: ["y1"]))
        #expect(send.entries.count == 1)
        #expect(send.takeArrivals(in: ["account": [try found("y1")]]).upIDs == ["cafe"])
    }

    @Test func aTransferNeedsTheSameAccount() throws {
        let transfer = UnresolvedSend.Entry(
            sourceIDs: ["move"],
            transaction: YNABCreateTransaction(
                accountID: "account",
                date: try LocalDate(isoDate: "2027-01-04"),
                amount: -5_000,
                transferPayeeID: "payee-holiday",
                cleared: "cleared"
            ),
            transferAccountID: "holiday",
            knownYNABIDs: []
        )
        var send = send(transfer)
        #expect(send.takeArrivals(in: ["account": [
            try found("other", #""transfer_account_id":"rainy""#),
            try found("spending", #""transfer_account_id":null"#)
        ]]).upIDs.isEmpty)
        #expect(send.takeArrivals(in: ["account": [try found("y1", #""transfer_account_id":"holiday""#)]]).upIDs == ["move"])
    }
}
