import Foundation
import Testing
@testable import TransactionKit

/// Rules added after the golden fixtures, each reproducing a misclassification
/// seen in real data. The fixtures still pass unchanged: their anonymised
/// names never agree, so the name-first stages find nothing there.
@Suite("Engine rules")
struct EngineRulesTests {
    @Test("Agreeing names let a shared cost win over a same-amount purchase")
    func namesPromoteSharedCost() throws {
        // YNAB holds your half of each bill. Amount alone pairs the 12.00
        // coffee with the 12.00 snack-bar row and strands both halves.
        let up = try upTransactions([
            bank("coffee-bill", "Market Lane Coffee", -1200, "2026-11-05"),
            bank("coffee-repay", "$partner", 600, "2026-11-06"),
            bank("snack-bill", "SNKPK", -2400, "2026-11-07"),
            bank("snack-repay", "$partner", 1200, "2026-11-11")
        ])
        let ynab = try ynabTransactions([
            budget("y-coffee", "Market Lane", -6000, "2026-11-05"),
            budget("y-snack", "SNKPK", -12000, "2026-11-07")
        ])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.matched.isEmpty)
        #expect(Set(result.splitsInYNAB.map(\.ynabID)) == ["y-coffee", "y-snack"])
        #expect(result.splitsInYNAB.first { $0.ynabID == "y-snack" }?.purchaseID == "snack-bill")
        #expect(result.queries.isEmpty)
        #expect(result.shareBlocks.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("A same-day shared cost beats a same-merchant bill a week away")
    func closestDateWinsOverKind() throws {
        // Two bills at the same cafe a week apart, both split. The first
        // bill equals the second YNAB row and the names agree, but each YNAB
        // row is explained by a same-day split.
        let up = try upTransactions([
            bank("cafe-1", "SQ *CAFE EXAMPLE", -2500, "2026-12-01"),
            bank("repay-1", "$partner", 1250, "2026-12-01"),
            bank("cafe-2", "SQ *CAFE EXAMPLE", -5000, "2026-12-08"),
            bank("repay-2", "$partner", 2500, "2026-12-10")
        ])
        let ynab = try ynabTransactions([
            budget("y-cafe-1", "Cafe Example", -12500, "2026-12-01"),
            budget("y-cafe-2", "Cafe Example", -25000, "2026-12-08")
        ])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        let first = try #require(result.splitsInYNAB.first { $0.ynabID == "y-cafe-1" })
        #expect(first.purchaseID == "cafe-1")
        #expect(first.depositID == "repay-1")
        let second = try #require(result.splitsInYNAB.first { $0.ynabID == "y-cafe-2" })
        #expect(second.purchaseID == "cafe-2")
        #expect(second.depositID == "repay-2")
        #expect(result.splitsInYNAB.count == 2)
        #expect(result.matched.isEmpty)
        #expect(result.amends.isEmpty)
        #expect(result.queries.isEmpty)
        #expect(result.shareBlocks.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("At equal date gap a named direct match beats a named shared cost")
    func pairWinsAtEqualGap() throws {
        let up = try upTransactions([
            bank("cafe-small", "SQ *CAFE EXAMPLE", -2000, "2026-12-03"),
            bank("cafe-large", "SQ *CAFE EXAMPLE", -4000, "2026-12-03"),
            bank("repay", "$partner", 2000, "2026-12-03")
        ])
        let ynab = try ynabTransactions([budget("y-cafe", "Cafe Example", -20000, "2026-12-03")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.matched.map(\.upID) == ["cafe-small"])
        #expect(result.matched.map(\.ynabID) == ["y-cafe"])
        #expect(result.splitsInYNAB.isEmpty)
        #expect(result.queries.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("A closer named direct match beats a farther named shared cost")
    func closerPairBeatsFartherTriple() throws {
        let up = try upTransactions([
            bank("cafe-large", "SQ *CAFE EXAMPLE", -4000, "2026-12-01"),
            bank("repay", "$partner", 2000, "2026-12-01"),
            bank("cafe-small", "SQ *CAFE EXAMPLE", -2000, "2026-12-03")
        ])
        let ynab = try ynabTransactions([budget("y-cafe", "Cafe Example", -20000, "2026-12-04")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.matched.map(\.upID) == ["cafe-small"])
        #expect(result.matched.first?.dayGap == 1)
        #expect(result.splitsInYNAB.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("A same-day payment to a partner beats a same-name purchase days away")
    func partnerPaymentKeepsItsSameDayRow() throws {
        // The bakery row records what you paid your partner for the bakery.
        // Your own bakery purchase six days later has no row yet.
        let up = try upTransactions([
            bank("pay-partner", "$partner", -480, "2026-11-03"),
            bank("bakery", "Example Bakery", -480, "2026-11-09")
        ])
        let ynab = try ynabTransactions([budget("y-bakery", "Example Bakery", -4800, "2026-11-03")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.matched.map(\.upID) == ["pay-partner"])
        #expect(result.matched.map(\.ynabID) == ["y-bakery"])
        #expect(result.adds.map(\.upID) == ["bakery"])
        #expect(result.queries.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("At equal date gap a name match beats a payment to a partner")
    func nameWinsOverPartnerAtEqualGap() throws {
        let up = try upTransactions([
            bank("a-pay-partner", "$partner", -480, "2026-11-03"),
            bank("bakery", "Example Bakery", -480, "2026-11-03")
        ])
        let ynab = try ynabTransactions([budget("y-bakery", "Example Bakery", -4800, "2026-11-03")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.matched.map(\.upID) == ["bakery"])
        #expect(result.adds.map(\.upID) == ["a-pay-partner"])
        #expect(result.totals.identityHolds)
    }

    @Test("At equal date gap a named shared cost beats a payment to a partner")
    func sharedCostWinsOverPartnerAtEqualGap() throws {
        let up = try upTransactions([
            bank("dinner", "Example Diner", -4000, "2026-11-03"),
            bank("repay", "$partner", 2000, "2026-11-04"),
            bank("pay-partner", "$partner", -2000, "2026-11-03")
        ])
        let ynab = try ynabTransactions([budget("y-dinner", "Example Diner", -20000, "2026-11-03")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.splitsInYNAB.map(\.purchaseID) == ["dinner"])
        #expect(result.matched.isEmpty)
        #expect(result.adds.map(\.upID) == ["pay-partner"])
        #expect(result.totals.identityHolds)
    }

    @Test("A payment to a partner does not jump ahead of a closer amount-only match")
    func closerAmountOnlyMatchBeatsPartner() throws {
        let up = try upTransactions([
            bank("pay-partner", "$partner", -1200, "2026-11-01"),
            bank("rent", "CommBank Savings", -1200, "2026-11-05")
        ])
        let ynab = try ynabTransactions([budget("y-rent", "The Gladstone", -12000, "2026-11-05")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.matched.map(\.upID) == ["rent"])
        #expect(result.adds.map(\.upID) == ["pay-partner"])
        #expect(result.totals.identityHolds)
    }

    @Test("A payment to a partner does not take a closer held-amount row")
    func closerHeldAmountBeatsPartner() throws {
        let up = try upTransactions([
            bank("pay-partner", "$partner", -6000, "2026-11-05"),
            bank("tab", "Example Bar", -6900, "2026-11-08", heldCents: -6000)
        ])
        let ynab = try ynabTransactions([budget("y-tab", "Example Bar", -60000, "2026-11-08")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.amends.map(\.upID) == ["tab"])
        #expect(result.matched.isEmpty)
        #expect(result.adds.map(\.upID) == ["pay-partner"])
        #expect(result.totals.identityHolds)
    }

    @Test("Without a partner list no outflow counts as a payment to a partner")
    func emptyPartnerListKeepsNamesFirst() throws {
        let up = try upTransactions([
            bank("pay-partner", "$partner", -480, "2026-11-03"),
            bank("bakery", "Example Bakery", -480, "2026-11-09")
        ])
        let ynab = try ynabTransactions([budget("y-bakery", "Example Bakery", -4800, "2026-11-03")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: []))

        #expect(result.matched.map(\.upID) == ["bakery"])
        #expect(result.adds.map(\.upID) == ["pay-partner"])
        #expect(result.totals.identityHolds)
    }

    @Test("Without agreeing names, amount-only matching is unchanged")
    func unrelatedNamesStillMatchOnAmount() throws {
        let up = try upTransactions([bank("rent", "CommBank Savings", -428875, "2026-11-01")])
        let ynab = try ynabTransactions([budget("y-rent", "The Gladstone", -4288750, "2026-11-01")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.matched.map(\.ynabID) == ["y-rent"])
    }

    @Test("Half repaid on a bill entered at full price asks for a correction")
    func repaymentOfFullPriceBill() throws {
        let up = try upTransactions([
            bank("dinner", "Don Tojo", -3050, "2026-11-07"),
            bank("repay", "$partner", 1525, "2026-11-11")
        ])
        let ynab = try ynabTransactions([budget("y-dinner", "Don Tojo", -30500, "2026-11-07")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        let correction = try #require(result.amends.first)
        #expect(result.amends.count == 1)
        #expect(correction.ynabID == "y-dinner")
        #expect(correction.upID == "dinner")
        #expect(correction.repaymentID == "repay")
        #expect(correction.ynabCents == -3050)
        #expect(correction.upCents == -1525)
        #expect(correction.deltaCents == 1525)
        #expect(result.shareBlocks.isEmpty)
        #expect(result.adds.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("A convincing unentered bill keeps priority over a full-price correction")
    func unenteredBillWinsOverFullPrice() throws {
        let up = try upTransactions([
            bank("entered", "Gojo Events", -2400, "2026-11-01"),
            bank("unentered", "Tokyo Motto", -2400, "2026-11-10"),
            bank("repay", "$partner", 1200, "2026-11-11")
        ])
        let ynab = try ynabTransactions([budget("y-entered", "Gojo Events", -24000, "2026-11-01")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.amends.isEmpty)
        #expect(result.shareBlocks.first?.chosenPurchaseID == "unentered")
        #expect(result.totals.identityHolds)
    }

    @Test("Only a partner can repay a bill in full")
    func fullRepaymentNeedsPartner() throws {
        let up = try upTransactions([
            bank("bill", "Bike Shop", -10000, "2026-11-02"),
            bank("saver", "Transfer from Holiday", 10000, "2026-11-03"),
            bank("bill-2", "Concert", -4500, "2026-11-04"),
            bank("partner", "$partner", 4500, "2026-11-05")
        ])
        let result = Reconciler().reconcile(up: up, ynab: [], parameters: .init(partners: ["$partner"]))

        #expect(result.repaid.map(\.creditID) == ["partner"])
        #expect(Set(result.adds.map(\.upID)) == ["bill", "saver"])
        #expect(result.totals.identityHolds)
    }

    @Test("A partner repaying the whole of an entered bill sets the YNAB row to zero")
    func fullRepaymentOfEnteredBill() throws {
        let up = try upTransactions([
            bank("bill", "Online Shop", -2399, "2026-11-05"),
            bank("repay", "$partner", 2399, "2026-11-09")
        ])
        let ynab = try ynabTransactions([budget("y-bill", "Online Shop", -23990, "2026-11-05")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        let correction = try #require(result.amends.first)
        #expect(result.amends.count == 1)
        #expect(correction.ynabID == "y-bill")
        #expect(correction.upID == "bill")
        #expect(correction.repaymentID == "repay")
        #expect(correction.ynabCents == -2399)
        #expect(correction.upCents == 0)
        #expect(correction.deltaCents == 2399)
        #expect(result.matched.contains { $0.upID == "bill" && $0.ynabID == "y-bill" })
        #expect(result.adds.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("An unentered bill keeps priority over a full repayment of an entered one")
    func unenteredBillWinsOverFullRepayment() throws {
        let up = try upTransactions([
            bank("bill", "Online Shop", -2399, "2026-11-05"),
            bank("cinema", "Cinema", -2399, "2026-11-08"),
            bank("repay", "$partner", 2399, "2026-11-09")
        ])
        let ynab = try ynabTransactions([budget("y-bill", "Online Shop", -23990, "2026-11-05")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.repaid.count == 1)
        #expect(result.repaid.first?.purchaseID == "cinema")
        #expect(result.repaid.first?.creditID == "repay")
        #expect(result.amends.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("A full repayment of an entered bill needs agreeing categories")
    func fullRepaymentNeedsSameCategory() throws {
        let up = try upTransactions([
            bank("bill", "Online Shop", -2399, "2026-11-05", category: "technology"),
            bank("repay", "$partner", 2399, "2026-11-09", category: "restaurants-and-cafes")
        ])
        let ynab = try ynabTransactions([budget("y-bill", "Online Shop", -23990, "2026-11-05")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.amends.isEmpty)
        #expect(result.adds.map(\.upID) == ["repay"])
        #expect(result.totals.identityHolds)
    }

    @Test("Only a partner can repay the whole of an entered bill")
    func fullRepaymentOfEnteredBillNeedsPartner() throws {
        let up = try upTransactions([
            bank("bill", "Online Shop", -2399, "2026-11-05"),
            bank("saver", "Transfer from Holiday", 2399, "2026-11-09")
        ])
        let ynab = try ynabTransactions([budget("y-bill", "Online Shop", -23990, "2026-11-05")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        #expect(result.amends.isEmpty)
        #expect(result.adds.map(\.upID) == ["saver"])
        #expect(result.totals.identityHolds)
    }

    @Test("A hold that settles for another amount corrects the pending entry")
    func heldAmountSettledDifferently() throws {
        let up = try upTransactions([
            bank("tab", "Bar Americano", -6900, "2026-11-08", heldCents: -6000)
        ])
        let ynab = try ynabTransactions([budget("y-tab", "Bar Americano", -60000, "2026-11-08")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(partners: ["$partner"]))

        let correction = try #require(result.amends.first)
        #expect(correction.ynabID == "y-tab")
        #expect(correction.deltaCents == -900)
        #expect(correction.repaymentID == nil)
        #expect(result.adds.isEmpty)
        #expect(result.queries.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("Payee names compare loosely")
    func payeeNameComparison() {
        #expect(PayeeNames.alike("Market Lane Coffee", "Market Lane"))
        #expect(PayeeNames.alike("Andrew's Hamburgers", "Andrew\u{2019}s Hamburguers"))
        #expect(PayeeNames.alike("SQ *COFFEE WEEKEND P,Melbourne", "Coffee Weekend"))
        #expect(PayeeNames.alike("Woolworths", "WOOLWORTHS"))
        #expect(!PayeeNames.alike("SQ *COFFEE WEEKEND P,Melbourne", "Diggy Doos Coffee"))
        #expect(!PayeeNames.alike("Market Lane Coffee", "SNKPK"))
        #expect(!PayeeNames.alike("CommBank Savings", "The Gladstone"))
    }

    // MARK: Shared account

    private var shared: ReconciliationParameters {
        .init(partners: ["$partner"], sharedAccount: true)
    }

    @Test("A shared account keeps a purchase and an equal deposit")
    func sharedAccountKeepsPurchaseAndEqualDeposit() throws {
        let up = try upTransactions([
            bank("purchase", "Greengrocer", -8_000, "2026-09-14"),
            bank("deposit", "$partner", 8_000, "2026-09-15")
        ])
        let personal = Reconciler().reconcile(up: up, ynab: [], parameters: .init(partners: ["$partner"]))
        let result = Reconciler().reconcile(up: up, ynab: [], parameters: shared)

        #expect(personal.repaid.count == 1)
        #expect(result.repaid.isEmpty)
        #expect(Set(result.adds.map(\.upID)) == ["purchase", "deposit"])
        #expect(result.totals.identityHolds)
    }

    @Test("A shared account never offers a half")
    func sharedAccountOffersNoHalf() throws {
        let up = try upTransactions([
            bank("purchase", "Greengrocer", -8_000, "2026-09-14"),
            bank("deposit", "$partner", 4_000, "2026-09-15")
        ])
        let result = Reconciler().reconcile(up: up, ynab: [], parameters: shared)

        #expect(result.shareBlocks.isEmpty)
        #expect(result.adds.count == 2)
        #expect(result.totals.identityHolds)
    }

    @Test("A shared account ignores halves already in YNAB", arguments: ["Greengrocer", "Something else"])
    func sharedAccountIgnoresExistingSplits(payee: String) throws {
        let up = try upTransactions([
            bank("purchase", "Greengrocer", -8_000, "2026-09-14"),
            bank("deposit", "$partner", 4_000, "2026-09-15")
        ])
        let ynab = try ynabTransactions([budget("half", payee, -40_000, "2026-09-14")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: shared)

        #expect(result.splitsInYNAB.isEmpty)
        #expect(result.adds.count == 2)
        #expect(result.queries.map(\.ynabID) == ["half"])
        #expect(result.totals.identityHolds)
    }

    @Test("A shared account never corrects a repaid bill", arguments: [4_000, 8_000])
    func sharedAccountDoesNotCorrectRepaidBills(repayment: Int) throws {
        let up = try upTransactions([
            bank("bill", "Power company", -8_000, "2026-09-14"),
            bank("deposit", "$partner", repayment, "2026-09-15")
        ])
        let ynab = try ynabTransactions([budget("entered", "Power company", -80_000, "2026-09-14")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: shared)

        #expect(result.amends.isEmpty)
        #expect(result.matched.count == 1)
        #expect(result.adds.map(\.upID) == ["deposit"])
        #expect(result.totals.identityHolds)
    }

    @Test("A shared account still cancels a shop's refund")
    func sharedAccountStillCancelsRefunds() throws {
        let up = try upTransactions([
            bank("purchase", "Shoe shop", -8_000, "2026-09-14"),
            bank("refund", "Shoe shop", 8_000, "2026-09-16")
        ])
        let result = Reconciler().reconcile(up: up, ynab: [], parameters: shared)

        #expect(result.reversals.count == 1)
        #expect(result.adds.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("A shared account still finds a mistyped amount")
    func sharedAccountStillFindsTypos() throws {
        let up = try upTransactions([bank("purchase", "Greengrocer", -8_420, "2026-09-14")])
        let ynab = try ynabTransactions([budget("typo", "Greengrocer", -84_000, "2026-09-14")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: shared)

        #expect(result.amends.map(\.ynabID) == ["typo"])
        #expect(result.totals.identityHolds)
    }

    @Test("A shared account still finds an amount entered while it was held")
    func sharedAccountStillFindsHeldAmounts() throws {
        let up = try upTransactions([bank("fuel", "Servo", -6_000, "2026-09-14", heldCents: -15_000)])
        let ynab = try ynabTransactions([budget("held", "Servo", -150_000, "2026-09-14")])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: shared)

        #expect(result.adds.isEmpty)
        #expect(result.amends.map(\.ynabID) == ["held"])
        #expect(result.totals.identityHolds)
    }

    @Test("A shared account doesn't ask for partners")
    func sharedAccountHasNoPartnerWarning() {
        #expect(Reconciler().reconcile(up: [], ynab: [], parameters: .init()).warnings == [.noPartnersConfigured])
        #expect(Reconciler().reconcile(up: [], ynab: [], parameters: .init(sharedAccount: true)).warnings.isEmpty)
    }

    // MARK: Transfers to linked Savers

    private var linked: ReconciliationParameters {
        .init(sharedAccount: true, transferLinks: ["saver-a": "ynab-a", "saver-b": "ynab-b"])
    }

    @Test("Moves to and from a linked Saver match its transfers")
    func transfersMatchBothWays() throws {
        let up = try upTransactions([
            bank("out", "Transfer to A", -30_000, "2026-09-14", transferAccount: "saver-a"),
            bank("in", "Transfer from B", 15_000, "2026-09-14", transferAccount: "saver-b")
        ])
        let ynab = try ynabTransactions([
            budget("row-out", "Transfer : A", -300_000, "2026-09-15", transferAccount: "ynab-a"),
            budget("row-in", "Transfer : B", 150_000, "2026-09-14", transferAccount: "ynab-b")
        ])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: linked)

        #expect(Set(result.matched.map { $0.upID + $0.ynabID }) == ["outrow-out", "inrow-in"])
        #expect(result.adds.isEmpty)
        #expect(result.totals.identityHolds)
    }

    @Test("A move never matches a transfer to another account or a spending entry", arguments: ["ynab-b", nil])
    func transferNeedsTheSameAccount(account: String?) throws {
        let up = try upTransactions([
            bank("out", "Transfer to A", -30_000, "2026-09-14", transferAccount: "saver-a")
        ])
        let ynab = try ynabTransactions([
            budget("row", "Transfer to A", -300_000, "2026-09-14", transferAccount: account)
        ])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: linked)

        #expect(result.matched.isEmpty)
        #expect(result.amends.isEmpty)
        #expect(result.adds.map(\.transferYNABAccountID) == ["ynab-a"])
        #expect(result.queries.map(\.ynabID) == ["row"])
        #expect(result.totals.identityHolds)
    }

    @Test("A purchase never takes a transfer's YNAB row")
    func purchaseNeverTakesATransfer() throws {
        let up = try upTransactions([bank("purchase", "Greengrocer", -30_000, "2026-09-14")])
        let ynab = try ynabTransactions([
            budget("row", "Transfer : A", -300_000, "2026-09-14", transferAccount: "ynab-a")
        ])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: linked)

        #expect(result.matched.isEmpty)
        #expect(result.adds.map(\.transferYNABAccountID) == [nil])
        #expect(result.queries.map(\.ynabID) == ["row"])
        #expect(result.totals.identityHolds)
    }

    @Test("Two equal moves to one Saver match one-to-one, closest dates first")
    func equalTransfersMatchOneToOne() throws {
        let up = try upTransactions([
            bank("first", "Transfer to A", -5_000, "2026-09-14", transferAccount: "saver-a"),
            bank("second", "Transfer to A", -5_000, "2026-09-16", transferAccount: "saver-a")
        ])
        let ynab = try ynabTransactions([
            budget("row", "Transfer : A", -50_000, "2026-09-16", transferAccount: "ynab-a")
        ])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: linked)

        #expect(result.matched.map(\.upID) == ["second"])
        #expect(result.adds.map(\.upID) == ["first"])
        #expect(result.totals.identityHolds)
    }

    @Test("A mistyped transfer is corrected only for the same account")
    func mistypedTransfers() throws {
        let up = try upTransactions([
            bank("out", "Transfer to A", -30_000, "2026-09-14", transferAccount: "saver-a")
        ])
        func amends(_ account: String?) throws -> [String] {
            let ynab = try ynabTransactions([
                budget("typo", "Transfer to A", -300_100, "2026-09-14", transferAccount: account)
            ])
            let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: linked)
            #expect(result.totals.identityHolds)
            return result.amends.map(\.ynabID)
        }

        #expect(try amends("ynab-a") == ["typo"])
        #expect(try amends("ynab-b").isEmpty)
        #expect(try amends(nil).isEmpty)
    }

    @Test("Money back from a linked Saver is never a repayment")
    func linkedInflowIsNeverARepayment() throws {
        let up = try upTransactions([
            bank("purchase", "Greengrocer", -8_000, "2026-09-14"),
            bank("full", "Transfer from A", 8_000, "2026-09-15", transferAccount: "saver-a"),
            bank("half", "Transfer from A", 4_000, "2026-09-15", transferAccount: "saver-a")
        ])
        let result = Reconciler().reconcile(
            up: up,
            ynab: [],
            parameters: .init(transferLinks: ["saver-a": "ynab-a"])
        )

        #expect(result.repaid.isEmpty)
        #expect(result.shareBlocks.isEmpty)
        #expect(result.adds.count == 3)
        #expect(result.totals.identityHolds)
    }

    @Test("A move to or from an unlinked Saver is never a bill or a repayment")
    func unlinkedSaverIsNeverShared() throws {
        func result(_ up: [String], _ rows: [String] = []) throws -> Reconciliation {
            let result = Reconciler().reconcile(
                up: try upTransactions(up),
                ynab: try ynabTransactions(rows),
                parameters: .init(unlinkedSavers: ["saver-a", "saver-b"])
            )
            #expect(result.totals.identityHolds)
            return result
        }
        let out = bank("out", "Transfer to A", -30_000, "2026-09-14", transferAccount: "saver-a")
        let half = bank("half", "Transfer from B", 15_000, "2026-09-15", transferAccount: "saver-b")
        let full = bank("full", "Transfer from B", 30_000, "2026-09-15", transferAccount: "saver-b")
        let purchase = bank("purchase", "Greengrocer", -30_000, "2026-09-14")
        let deposit = bank("deposit", "Friend", 15_000, "2026-09-15")

        for up in [[out, half], [out, full], [purchase, half], [purchase, full], [out, deposit]] {
            let result = try result(up)
            #expect(result.shareBlocks.isEmpty)
            #expect(result.repaid.isEmpty)
            #expect(result.adds.count == 2)
        }
        // Neither side of a half already in YNAB, whether or not the names agree.
        for payee in ["Greengrocer", "Something else"] {
            let row = budget("row", payee, -150_000, "2026-09-14")
            #expect(try result([purchase, half], [row]).splitsInYNAB.isEmpty)
        }
        // A bill in YNAB isn't corrected, and a transfer entered by hand isn't either.
        for deposit in [half, full] {
            let bill = budget("bill", "Greengrocer", -300_000, "2026-09-14")
            #expect(try result([purchase, deposit], [bill]).amends.isEmpty)
        }
        let entered = budget("entered", "Transfer : A", -300_000, "2026-09-14", transferAccount: "ynab-a")
        let matched = try result([out, deposit], [entered])
        #expect(matched.matched.map(\.upID) == ["out"])
        #expect(matched.amends.isEmpty)
    }

    @Test("With no links, a transfer is an ordinary transaction")
    func noLinksChangesNothing() throws {
        let up = try upTransactions([
            bank("out", "Transfer to A", -30_000, "2026-09-14", transferAccount: "saver-a")
        ])
        let ynab = try ynabTransactions([
            budget("row", "Transfer : A", -300_000, "2026-09-14", transferAccount: "ynab-a")
        ])
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init())

        #expect(up.first?.transferAccountID == "saver-a")
        #expect(result.matched.count == 1)
        #expect(result.totals.identityHolds)
    }

    // MARK: Equal purchases, one of them sent by the app

    /// A purchase the app didn't send, and the YNAB entry of the one it did.
    struct Twin: CustomTestStringConvertible, Sendable {
        let testDescription: String
        let otherID: String
        var otherShop = "Cafe"
        var otherDay = "2026-12-29"
        var payeeSent = "Cafe"
        /// What the entry is matched to when the engine doesn't know what was sent.
        let matchedWithoutSentIDs: String
    }

    @Test("An entry is matched to the purchase that was sent, not to its twin", arguments: [
        Twin(testDescription: "Same shop, sorts first", otherID: "a-other", matchedWithoutSentIDs: "a-other"),
        Twin(testDescription: "Same shop, sorts last", otherID: "z-other", matchedWithoutSentIDs: "m-sent"),
        Twin(testDescription: "Another shop, sorts first", otherID: "a-other", otherShop: "Bakery", matchedWithoutSentIDs: "m-sent"),
        Twin(testDescription: "Another shop, sorts last", otherID: "z-other", otherShop: "Bakery", matchedWithoutSentIDs: "m-sent"),
        Twin(testDescription: "Another shop, payee renamed, sorts first", otherID: "a-other", otherShop: "Bakery", payeeSent: "Lunch", matchedWithoutSentIDs: "a-other"),
        Twin(testDescription: "The day before, sorts first", otherID: "a-other", otherDay: "2026-12-28", matchedWithoutSentIDs: "m-sent"),
        Twin(testDescription: "The day before, sorts last", otherID: "z-other", otherDay: "2026-12-28", matchedWithoutSentIDs: "m-sent")
    ])
    func sentPurchaseBeatsItsTwin(twin: Twin) throws {
        let up = try upTransactions([
            bank("m-sent", "Cafe", -500, "2026-12-29"),
            bank(twin.otherID, twin.otherShop, -500, twin.otherDay)
        ])
        let ynab = try ynabTransactions([budget("entry", twin.payeeSent, -5_000, "2026-12-29")])

        for sharedAccount in [true, false] {
            let without = Reconciler().reconcile(up: up, ynab: ynab, parameters: .init(sharedAccount: sharedAccount))
            #expect(without.matched.map(\.upID) == [twin.matchedWithoutSentIDs])

            let with = Reconciler().reconcile(
                up: up,
                ynab: ynab,
                parameters: .init(sharedAccount: sharedAccount, sentIDs: ["m-sent"])
            )
            #expect(with.matched.map(\.upID) == ["m-sent"])
            #expect(with.adds.map(\.upID) == [twin.otherID])
            #expect(with.totals.identityHolds)
        }
    }

    @Test("Of two equal payments to a partner, the entry goes to the one sent")
    func sentPartnerPaymentBeatsItsTwin() throws {
        let up = try upTransactions([
            bank("a-other", "$partner", -500, "2026-12-29"),
            bank("m-sent", "$partner", -500, "2026-12-29")
        ])
        let ynab = try ynabTransactions([budget("entry", "Bakery", -5_000, "2026-12-29")])
        func matched(_ sentIDs: Set<String>) -> [String] {
            Reconciler().reconcile(
                up: up,
                ynab: ynab,
                parameters: .init(partners: ["$partner"], sentIDs: sentIDs)
            ).matched.map(\.upID)
        }
        #expect(matched([]) == ["a-other"])
        #expect(matched(["m-sent"]) == ["m-sent"])
    }

    @Test("Of two equal transfers to one Saver, the entry goes to the one sent")
    func sentTransferBeatsItsTwin() throws {
        let up = try upTransactions([
            bank("a-other", "Transfer to A", -5_000, "2026-09-14", transferAccount: "saver-a"),
            bank("m-sent", "Transfer to A", -5_000, "2026-09-14", transferAccount: "saver-a")
        ])
        let ynab = try ynabTransactions([
            budget("entry", "Transfer : A", -50_000, "2026-09-14", transferAccount: "ynab-a")
        ])
        var parameters = linked
        #expect(Reconciler().reconcile(up: up, ynab: ynab, parameters: parameters).matched.map(\.upID) == ["a-other"])

        parameters.sentIDs = ["m-sent"]
        let result = Reconciler().reconcile(up: up, ynab: ynab, parameters: parameters)
        #expect(result.matched.map(\.upID) == ["m-sent"])
        #expect(result.adds.map(\.upID) == ["a-other"])
        #expect(result.totals.identityHolds)
    }

    @Test("A sent purchase two days away doesn't beat an equal one of the same day")
    func closestDateBeatsSent() throws {
        let up = try upTransactions([
            bank("a-sent", "Cafe", -500, "2026-12-27"),
            bank("z-other", "Cafe", -500, "2026-12-29")
        ])
        let ynab = try ynabTransactions([budget("entry", "Cafe", -5_000, "2026-12-29")])
        let result = Reconciler().reconcile(
            up: up,
            ynab: ynab,
            parameters: .init(sharedAccount: true, sentIDs: ["a-sent"])
        )
        #expect(result.matched.map(\.upID) == ["z-other"])
        #expect(result.adds.map(\.upID) == ["a-sent"])
    }

    // MARK: Builders

    private func bank(
        _ id: String,
        _ description: String,
        _ cents: Int,
        _ day: String,
        heldCents: Int? = nil,
        category: String? = nil,
        transferAccount: String? = nil
    ) -> String {
        let hold = heldCents.map { #","holdInfo":{"amount":{"valueInBaseUnits":\#($0)}}"# } ?? ""
        let links = [("category", category), ("transferAccount", transferAccount)].compactMap { name, id in
            id.map { #""\#(name)":{"data":{"id":"\#($0)"}}"# }
        }
        let relationships = links.isEmpty ? "" : #","relationships":{\#(links.joined(separator: ","))}"#
        let type = cents > 0 ? "Deposit" : "Purchase"
        return #"{"id":"\#(id)","attributes":{"status":"SETTLED","description":"\#(description)","rawText":null,"transactionType":"\#(type)","createdAt":"\#(day)T12:00:00+11:00","amount":{"valueInBaseUnits":\#(cents)}\#(hold)}\#(relationships)}"#
    }

    private func budget(
        _ id: String,
        _ payee: String,
        _ milliunits: Int,
        _ day: String,
        transferAccount: String? = nil
    ) -> String {
        let transfer = transferAccount.map { #","transfer_account_id":"\#($0)""# } ?? ""
        return #"{"id":"\#(id)","date":"\#(day)","amount":\#(milliunits),"payee_name":"\#(payee)","cleared":"cleared","deleted":false\#(transfer)}"#
    }

    private func upTransactions(_ items: [String]) throws -> [UpTransaction] {
        let json = #"{"data":[\#(items.joined(separator: ","))]}"#
        return try JSONDecoder().decode(UpResponse.self, from: Data(json.utf8)).data
    }

    private func ynabTransactions(_ items: [String]) throws -> [YNABTransaction] {
        let json = #"{"data":{"transactions":[\#(items.joined(separator: ","))]}}"#
        return try JSONDecoder().decode(YNABResponse.self, from: Data(json.utf8)).normalizedTransactions().values
    }
}
