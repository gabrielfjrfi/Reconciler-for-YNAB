import Foundation
import Networking
import Testing
import TransactionKit
@testable import YNAB_Reconciler

/// One made-up YNAB entry; `extra` adds raw JSON fields.
private func entry(
    _ payee: String,
    _ category: String?,
    on date: String,
    extra: String = ""
) -> YNABTransaction {
    let categoryJSON = category.map { #""\#($0)""# } ?? "null"
    let json = #"{"id":"\#(UUID().uuidString)","date":"\#(date)","amount":-10000,"payee_name":"\#(payee)","category_id":\#(categoryJSON),"cleared":"cleared","deleted":false\#(extra)}"#
    return try! JSONDecoder().decode(YNABTransaction.self, from: Data(json.utf8))
}

/// What the app learns from past entries (plan 024).
struct CategoryHabitsTests {
    private let selectable: Set<String> = ["groceries", "health", "gifts"]

    private func habits(_ transactions: [YNABTransaction]) -> CategoryHabits {
        CategoryHabits(transactions: transactions, selectableIDs: selectable)
    }

    @Test func theLatestCategoryComesFirstWhateverTheOrder() {
        let old = entry("Corner Shop", "gifts", on: "2026-10-01")
        let new = entry("Corner Shop", "groceries", on: "2026-12-01")
        #expect(habits([old, new]).categoryIDs(forPayee: "Corner Shop") == ["groceries", "gifts"])
        #expect(habits([new, old]).categoryIDs(forPayee: "Corner Shop") == ["groceries", "gifts"])
    }

    @Test func aCategoryIsListedOnce() {
        let result = habits([
            entry("Corner Shop", "groceries", on: "2026-10-01"),
            entry("Corner Shop", "groceries", on: "2026-11-01")
        ])
        #expect(result.categoryIDs(forPayee: "Corner Shop") == ["groceries"])
    }

    @Test(arguments: ["corner cafe", " Corner  Café ", "CORNER CAFE"])
    func caseAccentsAndSpacesDoNotMatter(name: String) {
        let result = habits([entry("Corner Cafe", "gifts", on: "2026-12-01")])
        #expect(result.categoryIDs(forPayee: name) == ["gifts"])
    }

    @Test func aDifferentPayeeIsNotGuessed() {
        let result = habits([entry("Transfer from Alex", "gifts", on: "2026-12-01")])
        #expect(result.categoryIDs(forPayee: "Transfer from Sam").isEmpty)
        #expect(result.categoryIDs(forPayee: "").isEmpty)
    }

    @Test func transfersSplitsAndUnavailableCategoriesDoNotCount() {
        let result = habits([
            entry("Shop", nil, on: "2026-12-01"),
            entry("Shop", "hidden", on: "2026-12-02"),
            entry("Shop", "gifts", on: "2026-12-03", extra: #","transfer_account_id":"savings""#),
            entry("Shop", "gifts", on: "2026-12-04", extra: #","subtransactions":[{}]"#)
        ])
        #expect(result.categoryIDs(forPayee: "Shop").isEmpty)
        #expect(result.mostUsedCategoryIDs.isEmpty)
    }

    @Test func theMostUsedCategoriesAreOrderedByUse() {
        let result = habits([
            entry("A", "health", on: "2026-12-05"),
            entry("B", "groceries", on: "2026-12-01"),
            entry("C", "groceries", on: "2026-12-02")
        ])
        #expect(result.mostUsedCategoryIDs == ["groceries", "health"])
    }
}

/// Suggestions on the Reconcile screen: shown, never applied without the person (plan 024).
@MainActor
struct SuggestedCategoryTests {
    private func addRow(_ id: String, in model: ReconcileViewModel) throws -> ActionRow {
        try #require(model.actionGroups.first { $0.id == .add }?.rows.first { $0.id == id })
    }

    /// Installs one Up transaction and a history on top of the shared account's categories.
    private func model(
        payee: String,
        cents: Int,
        history: [YNABTransaction]
    ) throws -> (ReconcileViewModel, ActionRow) {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        let json = #"{"data":[{"id":"one","attributes":{"status":"SETTLED","description":"\#(payee)","rawText":null,"createdAt":"2027-01-04T12:00:00+11:00","amount":{"valueInBaseUnits":\#(cents)}}}]}"#
        model.installFixture(
            up: try JSONDecoder().decode(UpResponse.self, from: Data(json.utf8)).data,
            ynab: [],
            categories: model.categories,
            payees: [],
            readyToAssign: model.readyToAssign,
            history: history
        )
        return (model, try addRow("one", in: model))
    }

    @Test func aSuggestionIsNotAChoice() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        let row = try addRow("fake-greengrocer", in: model)
        #expect(model.suggestedCategory(for: row)?.name == "Groceries")
        #expect(model.draft(for: row).categoryID == nil)
        #expect(!model.isReadyToSend(row))
        #expect(!model.selectedRowIDs.contains(row.id))
    }

    @Test func confirmingSetsTheCategoryAndTicksTheRow() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        let row = try addRow("fake-greengrocer", in: model)
        model.toggleSelection(for: row)
        #expect(model.draft(for: row).categoryID == "fake-groceries")
        #expect(model.selectedRowIDs.contains(row.id))
        #expect(model.suggestedCategory(for: row) == nil)

        model.toggleSelection(for: row)
        #expect(!model.selectedRowIDs.contains(row.id))
        #expect(model.draft(for: row).categoryID == "fake-groceries")
    }

    @Test func nothingCanBeConfirmedWhileSendingIsBlocked() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        let row = try addRow("fake-greengrocer", in: model)
        model.balanceWarning = "Blocked"
        model.toggleSelection(for: row)
        #expect(model.draft(for: row).categoryID == nil)
    }

    @Test func transfersAndNewPayeesHaveNoSuggestion() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        #expect(model.suggestedCategory(for: try addRow("fake-holiday-out", in: model)) == nil)
        #expect(model.suggestedCategory(for: try addRow("fake-car-out", in: model)) == nil)
        let alex = try addRow("fake-alex-in", in: model)
        #expect(model.suggestedCategory(for: alex) == nil)
        // The radio button does nothing until a category is chosen.
        model.toggleSelection(for: alex)
        #expect(!model.selectedRowIDs.contains(alex.id))
    }

    @Test func changingThePayeeChangesTheSuggestion() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        let row = try addRow("fake-greengrocer", in: model)
        model.setPayee("Corner Bistro", for: row.id)
        #expect(model.suggestedCategory(for: row)?.name == "Eating out")
        model.setPayee("Somewhere new", for: row.id)
        #expect(model.suggestedCategory(for: row) == nil)
    }

    @Test func readyToAssignIsOnlySuggestedForMoneyIn() throws {
        let history = [
            entry("Alex", "fake-groceries", on: "2026-12-01"),
            entry("Alex", "fake-ready-to-assign", on: "2026-12-02")
        ]
        let (deposit, inRow) = try model(payee: "Alex", cents: 5_000, history: history)
        #expect(deposit.suggestedCategory(for: inRow)?.name == "Ready to Assign")
        // It has its own section in the card.
        #expect(deposit.suggestedCategories(for: inRow).map(\.name) == ["Groceries"])

        let (purchase, outRow) = try model(payee: "Alex", cents: -5_000, history: history)
        #expect(purchase.suggestedCategory(for: outRow)?.name == "Groceries")
    }

    @Test func theCardOffersTheMostUsedCategoriesForANewPayee() throws {
        let history = [
            entry("A", "fake-transport", on: "2026-12-01"),
            entry("B", "fake-groceries", on: "2026-12-02"),
            entry("C", "fake-groceries", on: "2026-12-03")
        ]
        let (purchase, outRow) = try model(payee: "New place", cents: -500, history: history)
        #expect(purchase.suggestedCategories(for: outRow).map(\.name) == ["Groceries", "Transport"])

        let (deposit, inRow) = try model(payee: "New place", cents: 500, history: history)
        #expect(deposit.suggestedCategories(for: inRow).isEmpty)
    }

    /// Plays an account with one purchase to enter; reads from a year ago can be made to fail.
    private final class HistoryTransport: HTTPTransport, @unchecked Sendable {
        let failsHistory: Bool
        let startDate: String

        init(failsHistory: Bool, startDate: String) {
            self.failsHistory = failsHistory
            self.startDate = startDate
        }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            let url = request.url!
            let path = url.path()
            var status = 200
            let body: String
            if path.hasSuffix("/transactions") {
                if url.absoluteString.contains("since_date=\(startDate)") {
                    body = #"{"data":{"transactions":[]}}"#
                } else {
                    status = failsHistory ? 403 : 200
                    body = #"{"data":{"transactions":[{"id":"old","date":"2026-01-01","amount":-1000,"payee_name":"Shop","category_id":"c","cleared":"cleared","deleted":false}]}}"#
                }
            } else if path.hasSuffix("/categories") {
                body = #"{"data":{"category_groups":[{"id":"g","name":"G","internal":false,"hidden":false,"deleted":false,"categories":[{"id":"c","name":"Food","internal":false,"hidden":false,"deleted":false}]}]}}"#
            } else if path.hasSuffix("/payees") {
                body = #"{"data":{"payees":[]}}"#
            } else if path.hasSuffix("/accounts") {
                body = #"{"data":{"accounts":[]}}"#
            } else {
                body = #"{"data":{"account":{"balance":0}}}"#
            }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            return (Data(body.utf8), response)
        }
    }

    @Test(arguments: [false, true])
    func aRefreshLearnsFromHistoryAndSurvivesWithoutIt(failsHistory: Bool) async throws {
        let suiteName = "SuggestedCategoryTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let settings = ReconcileSettings.defaults()
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: settings.startDate)
        let startDate = try LocalDate(year: parts.year!, month: parts.month!, day: parts.day!)
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage(),
            transport: HistoryTransport(failsHistory: failsHistory, startDate: startDate.description)
        )
        // The review token swaps in demo Up data, so only YNAB is asked.
        model.upToken = ReviewDemo.upToken
        model.ynabToken = "ynab-placeholder"
        model.settings.ynabPlanID = "plan"
        model.settings.ynabAccountID = "account"

        await model.refresh()

        #expect(model.lastRefreshDate != nil)
        #expect(model.reconciliation != nil)
        #expect(model.statusMessage == nil)
        #expect(model.categoryHabits.categoryIDs(forPayee: "Shop") == (failsHistory ? [] : ["c"]))
        // Older entries never reach the engine.
        #expect(model.actionGroups.first { $0.id == .query }?.rows.isEmpty == true)
    }
}

/// Dates and amounts beside an entry (plan 024).
@MainActor
struct EntryTextTests {
    private func date(_ iso: String) throws -> LocalDate { try LocalDate(isoDate: iso) }

    @Test func onlyTodayIsAWord() throws {
        let today = try date("2027-01-05")
        #expect(today.entryText(today: today) == "Today")
        let yesterday = try date("2027-01-04").entryText(today: today)
        #expect(yesterday.contains("4"))
        #expect(!yesterday.contains("2027"))
        #expect(yesterday != "Yesterday")
    }

    @Test func theYearAppearsOnlyWhenTheDateIsFarAway() throws {
        let today = try date("2027-01-05")
        #expect(!(try date("2026-12-28").entryText(today: today)).contains("2026"))
        #expect(try date("2026-01-05").entryText(today: today).contains("2026"))
        #expect(try date("2026-12-28").fullText.contains("2026"))
    }

    @Test func moneyInHasAPlusSign() {
        #expect(Money(cents: 60_000).signedDollars.hasPrefix("+$"))
        #expect(Money(cents: -3_240).signedDollars == "-$32.40")
        #expect(Money(cents: 0).signedDollars == "$0.00")
    }
}

/// The large title of the Reconcile screen (plan 024).
@MainActor
struct ResultTitleTests {
    private func emptyModel(balances: AccountBalances?) -> ReconcileViewModel {
        let model = ReconcileViewModel.sampleMode()
        model.installFixture(up: [], ynab: [], categories: [], payees: [])
        model.accountBalances = balances
        return model
    }

    @Test func rowsToSortComeFirst() {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        #expect(model.resultTitle == "5 to sort")
    }

    @Test func nothingToSortButBalancesDiffer() {
        let above = emptyModel(balances: AccountBalances(upCents: 10_000, ynabCents: 7_500))
        #expect(above.resultTitle == "$25.00 apart")
        // "No gap between UP and YNAB." and the confetti keep their own, older rule.
        #expect(above.hasNoDiscrepancies)
        let below = emptyModel(balances: AccountBalances(upCents: 7_500, ynabCents: 10_000))
        #expect(below.resultTitle == "$25.00 apart")
    }

    @Test func squaredNeedsNoRowsAndNoDifference() {
        let model = emptyModel(balances: AccountBalances(upCents: 7_500, ynabCents: 7_500))
        #expect(model.resultTitle == "You're squared!")
        #expect(model.hasNoDiscrepancies)
        #expect(emptyModel(balances: nil).resultTitle == "You're squared!")
    }

    @Test func aBlockedReconciliationIsNeverSquared() {
        let model = emptyModel(balances: AccountBalances(upCents: 0, ynabCents: 0))
        model.balanceWarning = "Blocked"
        #expect(model.resultTitle == "Reconcile")
    }

    @Test func afterSendingEverythingTheOldBalancesAreNotAGap() {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        let rows = model.actionGroups.flatMap(\.rows)
        model.pushedLog = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, Date()) })
        let sent = rows.reduce(0) { $0 + $1.balanceEffectCents }
        model.accountBalances = AccountBalances(upCents: sent, ynabCents: 0)
        #expect(model.resultTitle == "All sent")
    }

    @Test func beforeARefreshItNamesTheScreen() {
        #expect(ReconcileViewModel.fixtureLaunch(refreshFails: false).resultTitle == "Reconcile")
    }
}
