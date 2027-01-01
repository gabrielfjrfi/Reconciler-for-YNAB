import Foundation
import Testing
@testable import TransactionKit

/// Interest paid into Savers, matched outside the passes (SPEC.md §12).
@Suite("Saver interest")
struct SaverInterestTests {
    // MARK: What counts

    @Test("Only settled money in of type Interest, without a transfer account, is interest")
    func whatCounts() throws {
        #expect(SaverInterest.isInterest(try interest("a", 620)))
        #expect(!SaverInterest.isInterest(try interest("a", 620, transferAccount: "everyday")))
        #expect(!SaverInterest.isInterest(try interest("a", 620, type: "Transfer")))
        #expect(!SaverInterest.isInterest(try interest("a", 620, type: nil)))
        #expect(!SaverInterest.isInterest(try interest("a", -620)))
        #expect(!SaverInterest.isInterest(try interest("a", 0)))
        #expect(!SaverInterest.isInterest(try interest("a", 620, status: "HELD")))
    }

    @Test("Anything else on a Saver is neither matched nor missing")
    func otherTransactionsAreIgnored() throws {
        let result = match(
            [try interest("move", 620, type: "Transfer", transferAccount: "everyday")],
            [try entry("y", 6_200)]
        )
        #expect(result == SaverInterestResult(matched: [], corrections: [], missing: []))
    }

    // MARK: Matching

    @Test("Payee and category don't matter")
    func anyPayeeAndCategory() throws {
        let result = match([try interest("a", 620)], [try entry("y", 6_200, payee: "Up bonus", category: "other")])
        #expect(result.matched == [InterestMatch(upID: "a", ynabID: "y")])
        #expect(result.missing.isEmpty)
    }

    @Test("An entry dated the day before the period matches")
    func theDayBefore() throws {
        let result = match([try interest("a", 620, "2027-01-01")], [try entry("y", 6_200, "2026-12-31")])
        #expect(result.matched.map(\.ynabID) == ["y"])
    }

    @Test("Seven days apart match and eight don't, on either side", arguments: [
        ("2027-01-03", true), ("2027-01-02", false), ("2027-01-17", true), ("2027-01-18", false)
    ])
    func tolerance(date: String, matches: Bool) throws {
        let result = match([try interest("a", 620, "2027-01-10")], [try entry("y", 6_200, date)])
        #expect(result.matched.count == (matches ? 1 : 0))
        #expect(result.missing == (matches ? [] : ["a"]))
    }

    @Test("A transfer, money out or a deleted entry of the same amount never matches")
    func neverTransfersOrMoneyOut() throws {
        let result = match([try interest("a", 620)], [
            try entry("transfer", 6_200, transferAccount: "everyday"),
            try entry("out", -6_200),
            try entry("deleted", 6_200, deleted: true),
            try entry("near-transfer", 6_210, transferAccount: "everyday")
        ])
        #expect(result == SaverInterestResult(matched: [], corrections: [], missing: ["a"]))
    }

    @Test("Equal amounts match one to one, closest date first")
    func oneToOne() throws {
        let payments = [try interest("a", 620, "2027-01-01"), try interest("b", 620, "2027-01-05")]
        #expect(match(payments, [try entry("y", 6_200, "2027-01-04")]).matched == [InterestMatch(upID: "b", ynabID: "y")])
        #expect(match(payments, [try entry("y", 6_200, "2027-01-04")]).missing == ["a"])
        let both = match(payments, [try entry("y2", 6_200, "2027-01-05"), try entry("y1", 6_200, "2027-01-01")])
        #expect(Set(both.matched.map(\.ynabID)) == ["y1", "y2"])
        #expect(both.matched.first { $0.upID == "a" }?.ynabID == "y1")
    }

    @Test("At the same date gap the one sent by the app goes first, but never before a closer date")
    func sentFirst() throws {
        let twins = [try interest("a", 620), try interest("b", 620)]
        #expect(match(twins, [try entry("y", 6_200)]).matched.map(\.upID) == ["a"])
        #expect(match(twins, [try entry("y", 6_200)], sent: ["b"]).matched.map(\.upID) == ["b"])
        let further = [try interest("a", 620, "2027-01-01"), try interest("b", 620, "2027-01-02")]
        #expect(match(further, [try entry("y", 6_200, "2027-01-01")], sent: ["b"]).matched.map(\.upID) == ["a"])
    }

    // MARK: Corrections

    @Test("A correction needs at most 100 cents and 3 days", arguments: [
        (720, "2027-01-04", true), (520, "2027-01-01", true),
        (721, "2027-01-01", false), (720, "2027-01-05", false)
    ])
    func corrections(cents: Int, date: String, corrects: Bool) throws {
        let result = match([try interest("a", 620)], [try entry("y", cents * 10, date)])
        #expect(result.matched.isEmpty)
        #expect(result.missing == (corrects ? [] : ["a"]))
        #expect(result.corrections == (corrects ? [
            AmountCorrection(ynabID: "y", upID: "a", ynabCents: cents, upCents: 620, deltaCents: 620 - cents)
        ] : []))
    }

    @Test("An exact match goes before a correction")
    func exactBeforeCorrection() throws {
        let result = match(
            [try interest("near", 630), try interest("exact", 620)],
            [try entry("y", 6_200, "2027-01-07")]
        )
        #expect(result.matched.map(\.upID) == ["exact"])
        #expect(result.corrections.isEmpty)
        #expect(result.missing == ["near"])
    }

    @Test("The smallest difference is corrected first")
    func smallestDifferenceFirst() throws {
        let result = match([try interest("a", 620)], [try entry("far", 7_000), try entry("near", 6_300)])
        #expect(result.corrections.map(\.ynabID) == ["near"])
    }

    @Test("Two Savers in one account share its entries")
    func twoSaversInOneAccount() throws {
        let result = match(
            [try interest("holiday", 620), try interest("rainy", 1_435), try interest("home", 2_145)],
            [try entry("y1", 14_350), try entry("y2", 21_400)]
        )
        #expect(result.matched == [InterestMatch(upID: "rainy", ynabID: "y1")])
        #expect(result.corrections.map(\.upID) == ["home"])
        #expect(result.missing == ["holiday"])
    }

    // MARK: Builder

    @Test("Interest is created in the Saver's account as cleared money in")
    func builds() throws {
        let prepared = YNABPayloadBuilder().buildInterest(
            missing: [
                InterestToEnter(transaction: try interest("a", 620), accountID: "y-holiday"),
                InterestToEnter(transaction: try interest("b", 1_435), accountID: "y-rainy")
            ],
            selections: [
                SendSelection(rowID: "b", categoryID: "fund", payee: " Interest "),
                SendSelection(rowID: "a", categoryID: "trip", payee: "Interest")
            ],
            pushedIDs: []
        )
        let first = try LocalDate(isoDate: "2027-01-01")
        #expect(prepared.request.transactions == [
            YNABCreateTransaction(
                accountID: "y-rainy", date: first, amount: 14_350,
                payeeName: "Interest", categoryID: "fund", cleared: "cleared"
            ),
            YNABCreateTransaction(
                accountID: "y-holiday", date: first, amount: 6_200,
                payeeName: "Interest", categoryID: "trip", cleared: "cleared"
            )
        ])
        #expect(prepared.sourceIDs == [["b"], ["a"]])
        #expect(prepared.rejections.isEmpty)
        #expect(prepared.skippedLoggedRowIDs.isEmpty)
    }

    @Test("Interest gets the same rejections as other rows, and logged ids are skipped")
    func rejections() throws {
        let missing = try ["a", "b", "logged"].map {
            InterestToEnter(transaction: try interest($0, 620), accountID: "y")
        }
        let prepared = YNABPayloadBuilder().buildInterest(
            missing: missing,
            selections: [
                SendSelection(rowID: "a", categoryID: " ", payee: "Interest"),
                SendSelection(rowID: "b", categoryID: "c", payee: " "),
                SendSelection(rowID: "other", categoryID: "c", payee: "Interest"),
                SendSelection(rowID: "logged", categoryID: "c", payee: "Interest")
            ],
            pushedIDs: ["logged"]
        )
        #expect(prepared.request.transactions.isEmpty)
        #expect(prepared.sourceIDs.isEmpty)
        #expect(prepared.rejections == [
            SendRejection(rowID: "a", reason: .missingCategory),
            SendRejection(rowID: "b", reason: .emptyPayee),
            SendRejection(rowID: "other", reason: .unknownRow)
        ])
        #expect(prepared.skippedLoggedRowIDs == ["logged"])
    }

    // MARK: Helpers

    private func match(
        _ up: [UpTransaction],
        _ ynab: [YNABTransaction],
        sent: Set<String> = []
    ) -> SaverInterestResult {
        SaverInterest.match(up: up, ynab: ynab, tolerance: 7, amendTolerance: 100, amendDays: 3, sentIDs: sent)
    }

    private func interest(
        _ id: String,
        _ cents: Int,
        _ day: String = "2027-01-01",
        type: String? = "Interest",
        status: String = "SETTLED",
        transferAccount: String? = nil
    ) throws -> UpTransaction {
        let type = type.map { "\"\($0)\"" } ?? "null"
        let other = transferAccount.map { #"{"id":"\#($0)"}"# } ?? "null"
        return try JSONDecoder().decode(UpTransaction.self, from: Data(
            #"{"id":"\#(id)","attributes":{"status":"\#(status)","description":"Interest","rawText":null,"transactionType":\#(type),"createdAt":"\#(day)T03:00:00+11:00","amount":{"valueInBaseUnits":\#(cents)}},"relationships":{"transferAccount":{"data":\#(other)}}}"#.utf8
        ))
    }

    private func entry(
        _ id: String,
        _ milliunits: Int,
        _ day: String = "2027-01-01",
        payee: String = "Interest",
        category: String = "fund",
        transferAccount: String? = nil,
        deleted: Bool = false
    ) throws -> YNABTransaction {
        let transfer = transferAccount.map { #","transfer_account_id":"\#($0)""# } ?? ""
        return try JSONDecoder().decode(YNABTransaction.self, from: Data(
            #"{"id":"\#(id)","date":"\#(day)","amount":\#(milliunits),"payee_name":"\#(payee)","category_id":"\#(category)","cleared":"cleared","deleted":\#(deleted)\#(transfer)}"#.utf8
        ))
    }
}
