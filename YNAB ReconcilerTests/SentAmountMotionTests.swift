import Foundation
import Testing
@testable import YNAB_Reconciler

/// How the amounts on the card after a send move (plan 037).
@MainActor
struct SentAmountMotionTests {
    /// Spending, past zero, money in, and money in from below zero.
    nonisolated static let changes = [(35_000, 26_580), (4_500, -1_200), (2_000, 10_000), (-15_000, 165_000)]

    private func isClose(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.000_001 }

    @Test(arguments: changes)
    func untilThePauseEndsItShowsWhatThereWas(previous: Int, now: Int) {
        for elapsed in [-1, 0, 0.2, 0.45] {
            let motion = SentAmountMotion(from: previous, to: now, elapsed: elapsed)
            #expect(motion.cents == previous)
            #expect(motion.progress == 0)
            #expect(motion.grayOpacity == 0)
        }
    }

    @Test(arguments: changes)
    func theGrayChipIsInPlaceBeforeTheAmountMoves(previous: Int, now: Int) {
        let motion = SentAmountMotion(from: previous, to: now, elapsed: 1.85)
        #expect(motion.cents == previous)
        #expect(motion.progress == 0)
        #expect(isClose(motion.grayDistance, 1))
        #expect(isClose(motion.grayLift, 0))
        #expect(isClose(motion.grayOpacity, 1))
    }

    @Test(arguments: changes)
    func itEndsAtExactlyWhatIsLeft(previous: Int, now: Int) {
        for elapsed in [SentAmountMotion.duration, 4, 1_000] {
            let motion = SentAmountMotion(from: previous, to: now, elapsed: elapsed)
            #expect(motion.cents == now)
            #expect(motion.progress == 1)
            #expect(motion.grayOpacity == 0)
        }
    }

    @Test(arguments: changes)
    func theAmountOnlyGoesOneWay(previous: Int, now: Int) {
        let amounts = stride(from: 0, through: 3.5, by: 1.0 / 120).map {
            SentAmountMotion(from: previous, to: now, elapsed: $0).cents
        }
        for (earlier, later) in zip(amounts, amounts.dropFirst()) {
            #expect(now > previous ? later >= earlier : later <= earlier)
        }
    }

    @Test func aChangePastZeroPassesThroughIt() {
        // As far below as it was above, so it is at zero halfway.
        let halfway = 1.85 + 1.575 / 2
        #expect(SentAmountMotion(from: 2_000, to: -2_000, elapsed: halfway - 0.1).cents > 0)
        #expect(SentAmountMotion(from: 2_000, to: -2_000, elapsed: halfway).cents == 0)
        #expect(SentAmountMotion(from: 2_000, to: -2_000, elapsed: halfway + 0.1).cents < 0)
    }

    @Test func spendingFliesOffAndMoneyInSlidesIntoTheAmount() {
        let spending = SentAmountMotion(from: 35_000, to: 26_580, elapsed: 2.3)
        #expect(isClose(spending.grayDistance, 1))
        #expect(spending.grayLift > 0)
        let moneyIn = SentAmountMotion(from: 2_000, to: 10_000, elapsed: 2.3)
        #expect(moneyIn.grayDistance < 1)
        #expect(isClose(moneyIn.grayLift, 0))
    }
}
