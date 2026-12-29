import Foundation
import TransactionKit

/// The transfer from a Saver that paid for a purchase, shown on the purchase's own row.
struct CoverInfo: Equatable {
    /// The cover's Up transaction.
    let upID: String
    /// The Saver's name as Up shows it.
    let saverName: String
    let ynabAccountID: String
    let ynabAccountName: String
    /// Money coming in, so always positive.
    let cents: Int
}

/// Finds the purchases that were covered from a Saver. Up has no field that links a cover to its
/// purchase, so they are paired by amount and time. A wrong pairing between two purchases of the
/// same amount can't change what YNAB gets: both entries are sent as they are.
enum CoveredPurchases {
    private static let coverPrefix = "Cover from "

    /// The id of each covered purchase and of its cover. `rows` are the rows before pairing;
    /// a row whose Up id is in `pushedIDs` is never paired.
    static func pairs(
        rows: [ActionRow],
        transactions: [UpTransaction],
        pushedIDs: Set<String>
    ) -> [String: String] {
        let candidates = rows.filter { $0.kind == .add && !pushedIDs.contains($0.id) }
        let covers = candidates.filter { row in
            guard case .linked = row.transfer, row.balanceEffectCents > 0 else { return false }
            return row.title.range(of: coverPrefix, options: [.caseInsensitive, .anchored]) != nil
        }
        guard !covers.isEmpty else { return [:] }

        let amounts = Set(covers.map { -$0.balanceEffectCents })
        let purchases = candidates.filter { $0.transfer == nil && amounts.contains($0.balanceEffectCents) }
        let ids = Set((covers + purchases).map(\.id))
        var moments: [String: Date] = [:]
        for transaction in transactions where ids.contains(transaction.id) {
            moments[transaction.id] = moment(transaction.createdAt)
        }

        var possible: [(gap: TimeInterval, cover: String, purchase: String)] = []
        for cover in covers {
            guard let coveredAt = moments[cover.id] else { continue }
            for purchase in purchases where purchase.balanceEffectCents == -cover.balanceEffectCents {
                guard let boughtAt = moments[purchase.id], boughtAt <= coveredAt else { continue }
                possible.append((coveredAt.timeIntervalSince(boughtAt), cover.id, purchase.id))
            }
        }

        var result: [String: String] = [:]
        var usedCovers: Set<String> = []
        for pair in possible.sorted(by: { ($0.gap, $0.cover, $0.purchase) < ($1.gap, $1.cover, $1.purchase) }) {
            guard result[pair.purchase] == nil, usedCovers.insert(pair.cover).inserted else { continue }
            result[pair.purchase] = pair.cover
        }
        return result
    }

    /// Up's `createdAt`, with or without fractions of a second.
    private static func moment(_ createdAt: String) -> Date? {
        (try? Date(createdAt, strategy: .iso8601))
            ?? (try? Date(createdAt, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
}
