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

    @Test func linkedMovesAreTickedAndNeedNoCategory() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        #expect(model.selectedRowIDs == ["fake-holiday-out", "fake-rainy-in"])

        let holiday = try addRow("fake-holiday-out", in: model)
        #expect(holiday.transfer == .linked(ynabAccountID: "fake-ynab-holiday", accountName: "Holiday"))
        #expect(holiday.detail == "Transfer")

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

    @Test func anUntickedTransferStaysUnticked() async throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        model.toggleSelection(for: try addRow("fake-holiday-out", in: model))
        await model.refresh()
        #expect(model.selectedRowIDs == ["fake-rainy-in"])
    }

    @Test func changingALinkChangesTheRow() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        var links = model.saverLinks
        links["fake-saver-car"] = .ynabAccount(id: "fake-ynab-holiday")
        model.setSaverLinks(links)
        #expect(model.selectedRowIDs.contains("fake-car-out"))

        links["fake-saver-car"] = .notInYNAB
        model.setSaverLinks(links)
        let car = try addRow("fake-car-out", in: model)
        #expect(car.transfer == nil)
        #expect(car.isSendable)
        #expect(!model.selectedRowIDs.contains("fake-car-out"))
    }

    @Test func theReviewNamesTheTransferAndSendsAPayeeID() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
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
        #expect(status(up: 150, ynab: 100, [(-50, false)]) == .matchesAfterTransfers(count: 1))
        #expect(status(up: 50, ynab: 100, [(50, false)]) == .matchesAfterTransfers(count: 1))
        #expect(status(up: 170, ynab: 100, [(-50, false), (-20, true)]) == .matchesAfterTransfers(count: 1))
        #expect(status(up: 150, ynab: 100, [(-50, true)]) == .matchesAfterRefresh)
        #expect(status(up: 150, ynab: 100) == .moreInUp(cents: 50))
        #expect(status(up: 60, ynab: 100) == .moreInYNAB(cents: 40))
        #expect(status(up: 160, ynab: 100, [(-50, false)]) == .moreInUp(cents: 10))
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

        let mixed = SaverSummary([line("a", .moreInUp(cents: 5)), line("b", .matchesAfterTransfers(count: 1)), line("c", .matches)])
        #expect(mixed.attention.map(\.id) == ["a", "b"])
        #expect(mixed.matchingText == "1 other Saver matches")

        #expect(SaverSummary([line("a", .unlinked)]).matchingText == nil)
        #expect(SaverSummary([]).matchingText == nil)
    }

    @Test func theFixtureShowsEveryKindInOrder() {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        #expect(model.saverBalances.map(\.name) == ["Rainy day", "Car", "Holiday", "Home"])
        #expect(model.saverBalances.map(\.status) == [
            .moreInUp(cents: 1_240), .unlinked, .matchesAfterTransfers(count: 1), .matches
        ])

        model.settings.upAccountID = ""
        #expect(model.saverBalances.isEmpty)
        #expect(ReconcileViewModel.sampleMode().saverBalances.isEmpty)
    }
}

/// Reading YNAB again just before sending (plan 023).
@MainActor
struct SendCheckTests {
    /// Answers reads with `entries` and creates with `create`; records the creates.
    nonisolated private final class FakeYNAB: HTTPTransport, @unchecked Sendable {
        enum Answer { case created, status(Int), failure(any Error), body(String) }

        private let lock = NSLock()
        private var _entries: [String]
        private var _create: Answer
        private var _readFails = false
        private var _posts: [YNABCreateRequest] = []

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

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            func answer(_ status: Int, _ body: String) -> (Data, HTTPURLResponse) {
                (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            guard request.httpMethod == "POST" else {
                if readFails { throw URLError(.networkConnectionLost) }
                return answer(200, #"{"data":{"transactions":[\#(entries.joined(separator: ","))]}}"#)
            }
            let sent = try JSONDecoder().decode(YNABCreateRequest.self, from: request.httpBody ?? Data())
            lock.withLock { _posts.append(sent) }
            switch create {
            case .created:
                let ids = sent.transactions.indices.map { #""new-\#($0)""# }.joined(separator: ",")
                return answer(201, #"{"data":{"transaction_ids":[\#(ids)]}}"#)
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
    private func reviewing(_ ynab: FakeYNAB) throws -> ReconcileViewModel {
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage(),
            transport: ynab,
            confirmOwner: { true }
        )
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
        #expect(before.outstandingAfterCents == -10_000)
        #expect(after.outstandingAfterCents == -10_000)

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
            let ynab = FakeYNAB(create: answer)
            let model = try reviewing(ynab)
            await model.confirmSend()
            #expect(ynab.posts.count == 1)
            #expect(model.sendResultMessage == ReconcileViewModel.maybeSentMessage)
            #expect(model.pushedLog.isEmpty)
        }
    }

    @Test func afterATimeoutThatYNABSavedNothingIsSentTwice() async throws {
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = FakeYNAB(create: .failure(NetworkError.timedOut))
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
    }
}
