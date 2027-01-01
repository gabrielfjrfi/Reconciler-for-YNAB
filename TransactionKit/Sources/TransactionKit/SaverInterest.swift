import Foundation

/// Interest that is already in YNAB, and the entry that holds it.
public struct InterestMatch: Equatable, Sendable {
    public let upID: String
    public let ynabID: String

    public init(upID: String, ynabID: String) {
        self.upID = upID
        self.ynabID = ynabID
    }
}

/// What one YNAB account holds of the interest paid into the Savers linked to it.
public struct SaverInterestResult: Equatable, Sendable {
    public let matched: [InterestMatch]
    /// Entered with a slightly different amount. `repaymentID` is always nil.
    public let corrections: [AmountCorrection]
    /// The Up ids still to enter, oldest first.
    public let missing: [String]
}

/// Matches the interest Up pays into Savers, outside the six passes (SPEC.md §12).
public enum SaverInterest {
    /// Whether a transaction on a Saver's own account is interest. Moves to and from the Saver
    /// never are: pass 1t handles them from the everyday account's side.
    public static func isInterest(_ transaction: UpTransaction) -> Bool {
        transaction.transactionType == "Interest"
            && transaction.transferAccountID == nil
            && transaction.money.cents > 0
            && transaction.status == "SETTLED"
    }

    /// Call it once per YNAB account, with the interest of every Saver linked to it and the
    /// entries of that account only. Entries left over are not reported.
    public static func match(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        tolerance: Int,
        amendTolerance: Int,
        amendDays: Int,
        sentIDs: Set<String>
    ) -> SaverInterestResult {
        let interest = up.filter(isInterest)
        let entries = ynab.filter { !$0.deleted && $0.transferAccountID == nil && $0.money.cents > 0 }
        var usedUp: Set<String> = []
        var usedYNAB: Set<String> = []

        func claim(_ candidates: [Candidate]) -> [Candidate] {
            candidates.filter { candidate in
                guard !usedUp.contains(candidate.up.id), !usedYNAB.contains(candidate.ynab.id) else { return false }
                usedUp.insert(candidate.up.id)
                usedYNAB.insert(candidate.ynab.id)
                return true
            }
        }

        let all = interest.flatMap { payment in entries.map { Candidate(up: payment, ynab: $0) } }
        let matched = claim(
            all.filter { $0.deltaCents == 0 && $0.gap <= tolerance }.sorted {
                if $0.gap != $1.gap { return $0.gap < $1.gap }
                let sent = (sentIDs.contains($0.up.id), sentIDs.contains($1.up.id))
                if sent.0 != sent.1 { return sent.0 }
                return ($0.up.date, $0.up.id, $0.ynab.id) < ($1.up.date, $1.up.id, $1.ynab.id)
            }
        )
        let corrected = claim(
            all.filter { $0.deltaCents != 0 && abs($0.deltaCents) <= amendTolerance && $0.gap <= amendDays }.sorted {
                (abs($0.deltaCents), $0.gap, $0.ynab.id, $0.up.id)
                    < (abs($1.deltaCents), $1.gap, $1.ynab.id, $1.up.id)
            }
        )
        return SaverInterestResult(
            matched: matched.map { InterestMatch(upID: $0.up.id, ynabID: $0.ynab.id) },
            corrections: corrected.map {
                AmountCorrection(
                    ynabID: $0.ynab.id,
                    upID: $0.up.id,
                    ynabCents: $0.ynab.money.cents,
                    upCents: $0.up.money.cents,
                    deltaCents: $0.deltaCents
                )
            },
            missing: interest
                .filter { !usedUp.contains($0.id) }
                .sorted { ($0.date, $0.id) < ($1.date, $1.id) }
                .map(\.id)
        )
    }

    private struct Candidate {
        let up: UpTransaction
        let ynab: YNABTransaction
        let gap: Int
        let deltaCents: Int

        init(up: UpTransaction, ynab: YNABTransaction) {
            self.up = up
            self.ynab = ynab
            gap = abs(up.date.days(to: ynab.date))
            deltaCents = up.money.cents - ynab.money.cents
        }
    }
}
