import Foundation
import Networking
import TransactionKit

/// What the YNAB account shows about how each payee, and what each Saver pays for, is usually
/// categorised.
///
/// Built from past entries, so it learns from everything entered in YNAB, by hand or by the
/// app. It only ever suggests: nothing is categorised until the person confirms.
nonisolated struct CategoryHabits: Equatable, Sendable {
    /// Normalised payee name to its categories, the latest used first, without repeats.
    private let categoryIDsByPayee: [String: [String]]
    /// YNAB account to the categories of the purchases it covered, the latest first, without repeats.
    private let categoryIDsByCoveringAccount: [String: [String]]
    /// Every category in use, the most used first.
    let mostUsedCategoryIDs: [String]

    static let none = CategoryHabits(transactions: [], selectableIDs: [])

    /// `selectableIDs` are the categories that can be chosen now. Leaving the others out also
    /// drops splits, whose category is YNAB's own "Split".
    init(transactions: [YNABTransaction], selectableIDs: Set<String>) {
        // The last of two entries on one day counts as the later one.
        let latestFirst = transactions.enumerated()
            .sorted { ($0.element.date, $0.offset) > ($1.element.date, $1.offset) }
            .map(\.element)
        var byPayee: [String: [String]] = [:]
        var uses: [String: Int] = [:]
        for transaction in latestFirst {
            guard transaction.transferAccountID == nil,
                  transaction.subtransactions.isEmpty,
                  let categoryID = transaction.categoryID,
                  selectableIDs.contains(categoryID) else { continue }
            uses[categoryID, default: 0] += 1
            let payee = Self.normalized(transaction.payeeName)
            guard !payee.isEmpty, byPayee[payee]?.contains(categoryID) != true else { continue }
            byPayee[payee, default: []].append(categoryID)
        }
        categoryIDsByPayee = byPayee
        categoryIDsByCoveringAccount = Self.coveredCategoryIDs(latestFirst: latestFirst, selectableIDs: selectableIDs)
        mostUsedCategoryIDs = uses
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map(\.key)
    }

    /// The categories used for this payee, the latest first. Empty for a new payee.
    func categoryIDs(forPayee payee: String) -> [String] {
        categoryIDsByPayee[Self.normalized(payee)] ?? []
    }

    /// The categories of the purchases covered from this YNAB account, the latest first.
    func categoryIDs(coveredFrom accountID: String) -> [String] {
        categoryIDsByCoveringAccount[accountID] ?? []
    }

    /// Pairs each transfer in with a purchase of exactly the opposite amount, made the same day or
    /// up to 7 days before: closest date first, then YNAB id, each used once.
    private static func coveredCategoryIDs(
        latestFirst: [YNABTransaction],
        selectableIDs: Set<String>
    ) -> [String: [String]] {
        let transfers = latestFirst.filter { $0.transferAccountID != nil && $0.milliunits > 0 }
        guard !transfers.isEmpty else { return [:] }
        let purchases = Dictionary(
            grouping: latestFirst.filter { $0.transferAccountID == nil && $0.milliunits < 0 },
            by: \.milliunits
        )

        var possible: [(gap: Int, transfer: YNABTransaction, purchase: YNABTransaction)] = []
        for transfer in transfers {
            for purchase in purchases[-transfer.milliunits] ?? [] {
                let gap = purchase.date.days(to: transfer.date)
                if (0...7).contains(gap) { possible.append((gap, transfer, purchase)) }
            }
        }
        possible.sort { ($0.gap, $0.transfer.id, $0.purchase.id) < ($1.gap, $1.transfer.id, $1.purchase.id) }

        var categoryByTransfer: [String: String] = [:]
        var usedTransfers: Set<String> = []
        var usedPurchases: Set<String> = []
        /// Purchases whose transfer is certain. The others still make a later transfer doubtful.
        var settledPurchases: Set<String> = []
        for pair in possible {
            guard !usedTransfers.contains(pair.transfer.id),
                  !usedPurchases.contains(pair.purchase.id) else { continue }
            usedTransfers.insert(pair.transfer.id)
            usedPurchases.insert(pair.purchase.id)
            // Splits and unavailable categories take part, so that their transfer isn't
            // credited to another purchase, but they teach nothing.
            let fitting = Set(possible.lazy.filter {
                $0.transfer.id == pair.transfer.id
                    && $0.gap == pair.gap
                    && !settledPurchases.contains($0.purchase.id)
            }.map { usableCategoryID(of: $0.purchase, selectableIDs: selectableIDs) })
            guard fitting.count == 1 else { continue }
            settledPurchases.insert(pair.purchase.id)
            categoryByTransfer[pair.transfer.id] = fitting.first ?? nil
        }

        var result: [String: [String]] = [:]
        for transfer in transfers {
            guard let accountID = transfer.transferAccountID,
                  let categoryID = categoryByTransfer[transfer.id],
                  result[accountID]?.contains(categoryID) != true else { continue }
            result[accountID, default: []].append(categoryID)
        }
        return result
    }

    /// Nil for a split, no category, or one that can't be chosen now.
    private static func usableCategoryID(of purchase: YNABTransaction, selectableIDs: Set<String>) -> String? {
        guard purchase.subtransactions.isEmpty,
              let categoryID = purchase.categoryID,
              selectableIDs.contains(categoryID) else { return nil }
        return categoryID
    }

    /// The same payee whatever its case, accents or spacing.
    private static func normalized(_ payee: String) -> String {
        payee
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
