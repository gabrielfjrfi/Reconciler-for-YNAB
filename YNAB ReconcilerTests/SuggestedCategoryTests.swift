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

/// One made-up YNAB entry with an id and an amount, to pair transfers with purchases.
private func ynabEntry(
    _ id: String,
    _ milliunits: Int,
    on date: String,
    category: String? = nil,
    from account: String? = nil,
    payee: String = "Shop",
    isSplit: Bool = false
) -> YNABTransaction {
    let categoryJSON = category.map { #","category_id":"\#($0)""# } ?? ""
    let accountJSON = account.map { #","transfer_account_id":"\#($0)""# } ?? ""
    let splitJSON = isSplit ? #","subtransactions":[{}]"# : ""
    let json = #"{"id":"\#(id)","date":"\#(date)","amount":\#(milliunits),"payee_name":"\#(payee)"\#(categoryJSON)\#(accountJSON)\#(splitJSON),"cleared":"cleared","deleted":false}"#
    return try! JSONDecoder().decode(YNABTransaction.self, from: Data(json.utf8))
}

/// What the app learns from the purchases each Saver covered (plan 031).
struct CoveredCategoryTests {
    private func learned(_ transactions: YNABTransaction..., from account: String = "holiday") -> [String] {
        CategoryHabits(transactions: transactions, selectableIDs: ["trip", "food", "gifts"])
            .categoryIDs(coveredFrom: account)
    }

    private let cover = ynabEntry("t", 5_000, on: "2026-12-10", from: "holiday")

    @Test(arguments: ["2026-12-10", "2026-12-08", "2026-12-03"])
    func aPurchaseUpToSevenDaysBeforeCounts(date: String) {
        let purchase = ynabEntry("p", -5_000, on: date, category: "trip")
        #expect(learned(purchase, cover) == ["trip"])
        #expect(learned(purchase, cover, from: "rainy").isEmpty)
    }

    @Test(arguments: ["2026-12-11", "2026-12-02"])
    func afterTheTransferOrEightDaysBeforeDoesNot(date: String) {
        #expect(learned(ynabEntry("p", -5_000, on: date, category: "trip"), cover).isEmpty)
    }

    @Test func onlyExactlyTheOppositeAmountCounts() {
        #expect(learned(ynabEntry("p", -5_010, on: "2026-12-10", category: "trip"), cover).isEmpty)
        #expect(learned(ynabEntry("p", 5_000, on: "2026-12-10", category: "trip"), cover).isEmpty)
    }

    @Test func twoCategoriesAreTheLatestFirstWithoutRepeats() {
        #expect(learned(
            ynabEntry("p1", -1_000, on: "2026-10-01", category: "food"),
            ynabEntry("t1", 1_000, on: "2026-10-01", from: "holiday"),
            ynabEntry("p2", -2_000, on: "2026-11-01", category: "trip"),
            ynabEntry("t2", 2_000, on: "2026-11-01", from: "holiday"),
            ynabEntry("p3", -3_000, on: "2026-09-01", category: "trip"),
            ynabEntry("t3", 3_000, on: "2026-09-01", from: "holiday")
        ) == ["trip", "food"])
    }

    @Test func theClosestPurchaseWinsAndEachIsUsedOnce() {
        let near = ynabEntry("z-near", -5_000, on: "2026-12-09", category: "trip")
        let far = ynabEntry("a-far", -5_000, on: "2026-12-05", category: "food")
        #expect(learned(near, far, cover) == ["trip"])
        // The next transfer can only be for the other purchase.
        let second = ynabEntry("u", 5_000, on: "2026-12-11", from: "rainy")
        #expect(learned(near, far, cover, second, from: "rainy") == ["food"])
    }

    @Test func equalPurchasesWithDifferentCategoriesTeachNothing() {
        let trip = ynabEntry("p1", -5_000, on: "2026-12-10", category: "trip")
        let food = ynabEntry("p2", -5_000, on: "2026-12-10", category: "food")
        #expect(learned(trip, food, cover).isEmpty)
        // Nor does a second transfer, the same day or later: either purchase could be its own.
        for date in ["2026-12-10", "2026-12-11"] {
            let second = ynabEntry("u", 5_000, on: date, from: "rainy")
            #expect(learned(trip, food, cover, second).isEmpty)
            #expect(learned(trip, food, cover, second, from: "rainy").isEmpty)
        }
        // With one category there is no doubt.
        #expect(learned(trip, ynabEntry("p2", -5_000, on: "2026-12-10", category: "trip"), cover) == ["trip"])
    }

    @Test func splitsAndUnavailableCategoriesTeachNothing() {
        let split = ynabEntry("p", -5_000, on: "2026-12-10", category: "trip", isSplit: true)
        let hidden = ynabEntry("p", -5_000, on: "2026-12-10", category: "hidden")
        let none = ynabEntry("p", -5_000, on: "2026-12-10")
        let older = ynabEntry("older", -5_000, on: "2026-12-08", category: "food")
        for purchase in [split, hidden, none] {
            #expect(learned(purchase, cover).isEmpty)
            // The transfer isn't credited to a purchase further away instead.
            #expect(learned(purchase, older, cover).isEmpty)
        }
    }

    @Test func aTransferOutIsNotACover() {
        #expect(learned(
            ynabEntry("p", 5_000, on: "2026-12-10", category: "trip"),
            ynabEntry("t", -5_000, on: "2026-12-10", from: "holiday")
        ).isEmpty)
    }
}

/// The suggestion on a purchase covered from the Saver "Holiday" (plan 031).
@MainActor
struct CoveredSuggestionTests {
    private func category(_ name: String) -> YNABCategory {
        YNABCategory(id: name.lowercased(), name: name)
    }

    /// One covered purchase, Car Rental, with these categories and this history.
    private func model(
        categories names: [String],
        history: [YNABTransaction] = [],
        isCovered: Bool = true
    ) throws -> (ReconcileViewModel, ActionRow) {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true, coveredPurchase: true)
        let cover = #",{"id":"cover","attributes":{"status":"SETTLED","description":"Cover from Holiday","rawText":null,"createdAt":"2027-01-04T12:02:00+11:00","amount":{"valueInBaseUnits":6240}},"relationships":{"transferAccount":{"data":{"id":"fake-saver-holiday"}}}}"#
        let json = #"{"data":[{"id":"buy","attributes":{"status":"SETTLED","description":"Car Rental","rawText":null,"createdAt":"2027-01-04T12:00:00+11:00","amount":{"valueInBaseUnits":-6240}}}\#(isCovered ? cover : "")]}"#
        model.installFixture(
            up: try JSONDecoder().decode(UpResponse.self, from: Data(json.utf8)).data,
            ynab: [],
            categories: [YNABCategoryGroup(id: "g", name: "Group", categories: names.map(category))],
            payees: [],
            partnerHandles: "",
            readyToAssign: model.readyToAssign,
            upAccounts: model.upAccounts,
            ynabAccounts: model.ynabAccounts,
            history: history
        )
        let rows = model.actionGroups.first { $0.id == .add }?.rows ?? []
        let row = try #require(rows.first { $0.id == "buy" })
        #expect((row.cover != nil) == isCovered)
        return (model, row)
    }

    /// A purchase in this category and the transfer from Holiday that covered it.
    private func covered(_ category: String, _ milliunits: Int, on date: String) -> [YNABTransaction] {
        [
            ynabEntry("p\(milliunits)", -milliunits, on: date, category: category),
            ynabEntry("t\(milliunits)", milliunits, on: date, from: "fake-ynab-holiday")
        ]
    }

    private func payee(_ category: String, on date: String = "2026-12-20") -> YNABTransaction {
        ynabEntry("payee-\(category)", -99_000, on: date, category: category, payee: "Car Rental")
    }

    @Test func theSaversOnlyCategoryBeatsThePayees() throws {
        let (model, row) = try model(
            categories: ["Trips", "Transport", "Fuel"],
            history: covered("trips", 1_000, on: "2026-11-01") + [payee("transport")]
        )
        #expect(model.suggestedCategory(for: row)?.name == "Trips")
        #expect(model.suggestedCategories(for: row).map(\.name) == ["Trips", "Transport"])
        // Shown, never applied.
        #expect(model.draft(for: row).categoryID == nil)
        #expect(model.selectedRowIDs.isEmpty)
    }

    @Test func withSeveralThePayeesWinsAndTheSaversAreInThePicker() throws {
        let history = covered("trips", 1_000, on: "2026-11-01") + covered("food", 2_000, on: "2026-10-01")
        let (known, knownRow) = try model(
            categories: ["Trips", "Food", "Transport"],
            history: history + [payee("transport")]
        )
        #expect(known.suggestedCategory(for: knownRow)?.name == "Transport")
        #expect(known.suggestedCategories(for: knownRow).map(\.name) == ["Transport", "Trips", "Food"])

        // A new payee gets the Saver's latest.
        let (new, newRow) = try model(categories: ["Trips", "Food", "Transport"], history: history)
        #expect(new.suggestedCategory(for: newRow)?.name == "Trips")
        #expect(new.suggestedCategories(for: newRow).map(\.name) == ["Trips", "Food"])
    }

    @Test func thePickerHasThreeWithoutRepeats() throws {
        let (model, row) = try model(
            categories: ["Trips", "Food", "Transport", "Fuel"],
            history: covered("trips", 1_000, on: "2026-11-01") + covered("transport", 2_000, on: "2026-10-01")
                + [payee("transport"), payee("fuel", on: "2026-12-01"), payee("food", on: "2026-11-01")]
        )
        #expect(model.suggestedCategories(for: row).map(\.name) == ["Transport", "Fuel", "Food"])
    }

    @Test func aCategoryNamedLikeTheSaverIsUsedWhenNothingIsLearned() throws {
        let (one, oneRow) = try model(categories: ["Food", "Holiday trip", "Transport"], history: [payee("transport")])
        #expect(one.suggestedCategory(for: oneRow)?.name == "Holiday trip")
        #expect(one.suggestedCategories(for: oneRow).map(\.name) == ["Holiday trip", "Transport"])

        let (none, noneRow) = try model(categories: ["Food", "Transport"], history: [payee("transport")])
        #expect(none.suggestedCategory(for: noneRow)?.name == "Transport")

        let (two, twoRow) = try model(categories: ["Holiday trip", "Holiday gifts", "Transport"], history: [payee("transport")])
        #expect(two.suggestedCategory(for: twoRow)?.name == "Transport")
        #expect(two.suggestedCategories(for: twoRow).map(\.name) == ["Transport"])

        // What was learned goes before the name.
        let (learned, learnedRow) = try model(
            categories: ["Food", "Holiday trip"],
            history: covered("food", 1_000, on: "2026-11-01")
        )
        #expect(learned.suggestedCategory(for: learnedRow)?.name == "Food")
    }

    @Test func aRowWithoutACoverIgnoresTheSaver() throws {
        let (model, row) = try model(
            categories: ["Holiday trip", "Trips", "Transport"],
            history: covered("trips", 1_000, on: "2026-11-01") + [payee("transport")],
            isCovered: false
        )
        #expect(model.suggestedCategory(for: row)?.name == "Transport")
        #expect(model.suggestedCategories(for: row).map(\.name) == ["Transport"])
    }

    @Test func readyToAssignIsNeverSuggested() throws {
        let (model, row) = try model(
            categories: ["Food"],
            history: covered("fake-ready-to-assign", 1_000, on: "2026-11-01")
        )
        #expect(model.suggestedCategory(for: row) == nil)
        #expect(!model.suggestedCategories(for: row).contains { $0.id == "fake-ready-to-assign" })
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
        // So neither "No gap between UP and YNAB." nor the confetti appears.
        #expect(!above.hasNoDiscrepancies)
        let below = emptyModel(balances: AccountBalances(upCents: 7_500, ynabCents: 10_000))
        #expect(below.resultTitle == "$25.00 apart")
    }

    @Test func reconciledNeedsNoRowsAndNoDifference() {
        let model = emptyModel(balances: AccountBalances(upCents: 7_500, ynabCents: 7_500))
        #expect(model.resultTitle == "Reconciled")
        #expect(model.hasNoDiscrepancies)
        #expect(emptyModel(balances: nil).resultTitle == "Reconciled")
    }

    @Test func aBlockedReconciliationIsNeverReconciled() {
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
