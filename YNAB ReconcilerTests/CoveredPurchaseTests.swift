import Foundation
import Networking
import Testing
import TransactionKit
@testable import YNAB_Reconciler

/// A purchase covered from a Saver is one row (plan 029).
@MainActor
struct CoveredPurchaseTests {
    private struct Entry {
        let id: String
        let description: String
        let cents: Int
        let at: String
        var saver: String?
    }

    private static let purchase = Entry(id: "buy", description: "Car Rental", cents: -6_240, at: "2027-01-04T12:00:00+11:00")
    private static let cover = Entry(id: "cover", description: "Cover from Holiday", cents: 6_240, at: "2027-01-04T12:02:00+11:00", saver: "fake-saver-holiday")

    /// The covered-purchase accounts and links with other Up transactions.
    private func model(_ entries: [Entry], pushed: Set<String> = []) throws -> ReconcileViewModel {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true, coveredPurchase: true)
        model.pushedLog = Dictionary(uniqueKeysWithValues: pushed.map { ($0, Date()) })
        let items = entries.map { entry in
            let other = entry.saver.map { #","relationships":{"transferAccount":{"data":{"id":"\#($0)"}}}"# } ?? ""
            return #"{"id":"\#(entry.id)","attributes":{"status":"SETTLED","description":"\#(entry.description)","rawText":null,"createdAt":"\#(entry.at)","amount":{"valueInBaseUnits":\#(entry.cents)}}\#(other)}"#
        }
        model.installFixture(
            up: try JSONDecoder().decode(UpResponse.self, from: Data(#"{"data":[\#(items.joined(separator: ","))]}"#.utf8)).data,
            ynab: [],
            categories: model.categories,
            payees: [],
            partnerHandles: "",
            upAccounts: model.upAccounts,
            ynabAccounts: model.ynabAccounts,
            history: []
        )
        #expect(model.reconciliation?.totals.identityHolds == true)
        return model
    }

    private func addRows(in model: ReconcileViewModel) -> [ActionRow] {
        model.actionGroups.first { $0.id == .add }?.rows ?? []
    }

    /// Purchase id to cover id, for the rows shown.
    private func pairs(in model: ReconcileViewModel) -> [String: String] {
        Dictionary(uniqueKeysWithValues: addRows(in: model).compactMap { row in row.cover.map { (row.id, $0.upID) } })
    }

    private let groceries = YNABCategory(id: "fake-groceries", name: "Groceries")

    // MARK: Pairing

    @Test func aPairIsOneRow() throws {
        let model = try model([Self.purchase, Self.cover])
        let row = try #require(addRows(in: model).first)
        #expect(addRows(in: model).count == 1)
        #expect(row.id == "buy")
        #expect(row.title == "Car Rental")
        #expect(row.balanceEffectCents == -6_240)
        #expect(row.cover == CoverInfo(
            upID: "cover",
            saverName: "Holiday",
            ynabAccountID: "fake-ynab-holiday",
            ynabAccountName: "Holiday",
            cents: 6_240
        ))
        #expect(model.resultTitle == "1 to sort")
        #expect(model.actionGroups.first { $0.id == .add }?.subtotalCents == 0)
    }

    @Test func theDescriptionIgnoresCase() throws {
        let cover = Entry(id: "cover", description: "COVER FROM Holiday", cents: 6_240, at: Self.cover.at, saver: "fake-saver-holiday")
        #expect(pairs(in: try model([Self.purchase, cover])) == ["buy": "cover"])
    }

    @Test func timesAreComparedAsMoments() throws {
        // 12:01 in Sydney, written in UTC and with fractions of a second.
        let sameMoment = Entry(id: "cover", description: "Cover from Holiday", cents: 6_240, at: "2027-01-04T01:01:00.500Z", saver: "fake-saver-holiday")
        #expect(pairs(in: try model([Self.purchase, sameMoment])) == ["buy": "cover"])
        let atOnce = Entry(id: "cover", description: "Cover from Holiday", cents: 6_240, at: Self.purchase.at, saver: "fake-saver-holiday")
        #expect(pairs(in: try model([Self.purchase, atOnce])) == ["buy": "cover"])
    }

    @Test(arguments: [
        // Older than the purchase.
        Entry(id: "cover", description: "Cover from Holiday", cents: 6_240, at: "2027-01-04T11:59:00+11:00", saver: "fake-saver-holiday"),
        // Another amount: a partial cover.
        Entry(id: "cover", description: "Cover from Holiday", cents: 6_000, at: "2027-01-04T12:02:00+11:00", saver: "fake-saver-holiday"),
        // Money from a Saver that isn't a cover.
        Entry(id: "cover", description: "Transfer from Holiday", cents: 6_240, at: "2027-01-04T12:02:00+11:00", saver: "fake-saver-holiday"),
        // A Saver that isn't tracked in YNAB.
        Entry(id: "cover", description: "Cover from Gifts", cents: 6_240, at: "2027-01-04T12:02:00+11:00", saver: "fake-saver-gifts")
    ])
    private func anythingElseStaysTwoRows(other: Entry) throws {
        let model = try model([Self.purchase, other])
        #expect(pairs(in: model).isEmpty)
        #expect(addRows(in: model).count == 2)
        #expect(model.resultTitle == "2 to sort")
    }

    @Test func anUnlinkedSaverStaysTwoRows() throws {
        let model = try model([Self.purchase, Self.cover])
        var links = model.saverLinks
        links["fake-saver-holiday"] = nil
        model.setSaverLinks(links)
        #expect(pairs(in: model).isEmpty)
        #expect(addRows(in: model).count == 2)
    }

    @Test func theClosestInTimeWinsAndEachIsUsedOnce() throws {
        let earlier = Entry(id: "a-buy", description: "Car Rental", cents: -6_240, at: "2027-01-04T09:00:00+11:00")
        let oneCover = try model([earlier, Self.purchase, Self.cover])
        #expect(pairs(in: oneCover) == ["buy": "cover"])
        #expect(addRows(in: oneCover).map(\.id).sorted() == ["a-buy", "buy"])

        let second = Entry(id: "cover-2", description: "Cover from Holiday", cents: 6_240, at: "2027-01-04T12:05:00+11:00", saver: "fake-saver-holiday")
        let twoCovers = try model([earlier, Self.purchase, Self.cover, second])
        #expect(pairs(in: twoCovers) == ["buy": "cover", "a-buy": "cover-2"])
        #expect(addRows(in: twoCovers).count == 2)
    }

    @Test func tiesGoByUpID() throws {
        let twin = Entry(id: "a-buy", description: "Car Rental", cents: -6_240, at: Self.purchase.at)
        #expect(pairs(in: try model([Self.purchase, twin, Self.cover])) == ["a-buy": "cover"])
    }

    @Test(arguments: ["buy", "cover"])
    func aLoggedHalfIsNotPaired(id: String) throws {
        let model = try model([Self.purchase, Self.cover], pushed: [id])
        #expect(pairs(in: model).isEmpty)
        #expect(addRows(in: model).count == 1)
        #expect(model.actionGroups.first { $0.id == .sent }?.rows.map(\.id) == [id])
    }

    // MARK: Ticking

    @Test func bothAreTickedAndUntickedTogether() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true, coveredPurchase: true)
        let row = try #require(addRows(in: model).first)
        #expect(model.selectedRowIDs.isEmpty)
        #expect(!model.canReview)

        // The circle confirms the suggested category.
        model.toggleSelection(for: row)
        #expect(model.draft(for: row).categoryName == "Holiday trip")
        #expect(model.selectedRowIDs == ["fake-car-rental", "fake-cover"])
        #expect(model.selectedSendCount == 1)

        model.toggleSelection(for: row)
        #expect(model.selectedRowIDs.isEmpty)
    }

    @Test func choosingAndClearingTheCategoryMovesBoth() throws {
        let model = try model([Self.purchase, Self.cover])
        let row = try #require(addRows(in: model).first)
        model.setCategory(groceries, for: row)
        #expect(model.selectedRowIDs == ["buy", "cover"])
        model.setCategory(nil, for: row)
        #expect(model.selectedRowIDs.isEmpty)
    }

    @Test func reconcilingAgainKeepsThePairTogether() async throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true, coveredPurchase: true)
        // A cover ticked on its own doesn't stay ticked once it is part of a pair.
        model.selectedRowIDs = ["fake-cover"]
        await model.refresh()
        #expect(model.selectedRowIDs.isEmpty)

        model.toggleSelection(for: try #require(addRows(in: model).first))
        await model.refresh()
        #expect(model.selectedRowIDs == ["fake-car-rental", "fake-cover"])
    }

    // MARK: Review and request

    @Test func theRequestIsTheSameAsForTwoRows() throws {
        let paired = try model([Self.purchase, Self.cover])
        paired.setCategory(groceries, for: try #require(addRows(in: paired).first))
        paired.prepareReview()

        // The same entries, but the cover is older, so they stay two rows.
        let early = Entry(id: "cover", description: "Cover from Holiday", cents: 6_240, at: "2027-01-04T11:59:00+11:00", saver: "fake-saver-holiday")
        let separate = try model([Self.purchase, early])
        for row in addRows(in: separate) {
            if row.transfer == nil {
                separate.setCategory(groceries, for: row)
            } else {
                separate.toggleSelection(for: row)
            }
        }
        separate.prepareReview()

        let one = try #require(paired.review)
        let two = try #require(separate.review)
        #expect(one.prepared.request.transactions.count == 2)
        #expect(one.payloadJSON == two.payloadJSON)
        #expect(one.countLabel == "1 transaction")
        #expect(two.countLabel == "2 transactions")
        #expect(one.rows.map(\.payee) == ["Car Rental"])
        #expect(one.rows.map(\.coveredFrom) == ["Holiday"])
        #expect(two.rows.allSatisfy { $0.coveredFrom == nil })
        #expect(one.entries.count == 2)
    }

    /// Answers every read of the entries with `entries`, and records whether anything was posted.
    nonisolated private final class StubYNAB: HTTPTransport, @unchecked Sendable {
        private let entries: String
        private let lock = NSLock()
        private var _posts = 0
        var posts: Int { lock.withLock { _posts } }

        init(entries: String) { self.entries = entries }

        func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
            if request.httpMethod == "POST" { lock.withLock { _posts += 1 } }
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (Data(#"{"data":{"transactions":[\#(entries)]}}"#.utf8), response)
        }
    }

    private static let savedPurchase = #"{"id":"y1","date":"2027-01-04","amount":-62400,"payee_name":"Car Rental","cleared":"cleared","deleted":false}"#
    private static let savedCover = #"{"id":"y2","date":"2027-01-04","amount":62400,"payee_name":"Transfer : Holiday","transfer_account_id":"fake-ynab-holiday","cleared":"cleared","deleted":false}"#

    /// The covered purchase in review, with YNAB holding `entries` by the time it is checked.
    private func checked(_ entries: String) async throws -> SendReview {
        let suiteName = "CoveredPurchaseTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let ynab = StubYNAB(entries: entries)
        let model = ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage(),
            transport: ynab,
            confirmOwner: { true },
            pause: { _ in }
        )
        model.settings.sharedAccount = true
        model.settings.clearSaverSide = false
        model.installSharedAccount(coveredPurchase: true)
        model.setSaverLinks(["fake-saver-holiday": .ynabAccount(id: "fake-ynab-holiday")])
        model.toggleSelection(for: try #require(addRows(in: model).first))
        model.prepareReview()
        #expect(model.review?.countLabel == "1 transaction")
        await model.confirmSend()
        #expect(ynab.posts == 0)
        return try #require(model.review)
    }

    @Test func aPairAlreadyInYNABCountsOnce() async throws {
        let review = try await checked("\(Self.savedPurchase),\(Self.savedCover)")
        #expect(review.rows.isEmpty)
        #expect(review.removed.map(\.row.payee) == ["Car Rental"])
        #expect(review.removed.first?.row.coveredFrom == "Holiday")
        #expect(review.alreadyInYNABCount == 1)
        #expect(!review.hasMovements)
    }

    @Test func oneHalfAlreadyInYNABSplitsThePair() async throws {
        let withoutCover = try await checked(Self.savedCover)
        #expect(withoutCover.removed.map(\.row.payee) == ["Transfer from Holiday"])
        #expect(withoutCover.rows.map(\.payee) == ["Car Rental"])
        #expect(withoutCover.rows.first?.coveredFrom == nil)
        #expect(withoutCover.noticeText.contains("Only \u{201C}Transfer from Holiday\u{201D} was taken out."))
        #expect(withoutCover.everydayMovement?.cents == -6_240)
        #expect(withoutCover.saverMovements.isEmpty)

        let withoutPurchase = try await checked(Self.savedPurchase)
        #expect(withoutPurchase.removed.map(\.row.payee) == ["Car Rental"])
        #expect(withoutPurchase.removed.first?.row.coveredFrom == nil)
        #expect(withoutPurchase.rows.map(\.payee) == ["Transfer from Holiday"])
        #expect(withoutPurchase.everydayMovement?.cents == 6_240)
        #expect(withoutPurchase.saverMovements.map(\.cents) == [-6_240])
    }

    // MARK: What will move

    @Test func aCoveredPurchaseMovesOnlyTheSaver() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true, coveredPurchase: true)
        model.toggleSelection(for: try #require(addRows(in: model).first))
        model.prepareReview()
        let review = try #require(model.review)
        #expect(review.everydayMovement == nil)
        #expect(review.saverMovements.map(\.title) == ["Holiday will move"])
        #expect(review.saverMovements.map(\.cents) == [-6_240])
    }

    @Test func movementsNameTheAccountsAsYNABDoes() throws {
        let model = ReconcileViewModel.sharedAccountLaunch(linked: true)
        for id in ["fake-greengrocer", "fake-holiday-out", "fake-rainy-in"] {
            model.toggleSelection(for: try #require(addRows(in: model).first { $0.id == id }))
        }
        model.prepareReview()
        let review = try #require(model.review)
        #expect(review.everydayMovement?.title == "YNAB 2Up will move")
        #expect(review.everydayMovement?.cents == -23_420)
        #expect(review.saverMovements.map(\.title) == ["Holiday will move", "Rainy Day Fund will move"])
        #expect(review.saverMovements.map(\.cents) == [30_000, -15_000])
    }

    @Test func entriesForOneAccountAreAddedUpAndZeroHasNoLine() throws {
        func transfer(_ id: String, _ cents: Int, _ account: ReviewAccount) throws -> ReviewRow {
            ReviewRow(id: id, date: try LocalDate(isoDate: "2027-01-04"), payee: "Transfer", category: "", cents: cents, saverAccount: account)
        }
        let holiday = ReviewAccount(id: "h", name: "Holiday")
        let rainy = ReviewAccount(id: "r", name: "Rainy")
        var review = SendReview.fixturePreview()
        review.entries = [
            try transfer("1", -500, holiday), try transfer("2", 300, rainy),
            try transfer("3", -200, holiday), try transfer("4", -300, rainy)
        ]
        #expect(review.saverMovements.map(\.cents) == [700])
        #expect(review.everydayMovement?.cents == -700)
        // Without a known name it is just YNAB.
        #expect(review.everydayMovement?.title == "YNAB will move")
    }
}
