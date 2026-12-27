import Foundation
import Networking
import TransactionKit

/// What the YNAB account shows about how each payee is usually categorised.
///
/// Built from past entries, so it learns from everything entered in YNAB, by hand or by the
/// app. It only ever suggests: nothing is categorised until the person confirms.
nonisolated struct CategoryHabits: Equatable, Sendable {
    /// Normalised payee name to its categories, the latest used first, without repeats.
    private let categoryIDsByPayee: [String: [String]]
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
        mostUsedCategoryIDs = uses
            .sorted { ($1.value, $0.key) < ($0.value, $1.key) }
            .map(\.key)
    }

    /// The categories used for this payee, the latest first. Empty for a new payee.
    func categoryIDs(forPayee payee: String) -> [String] {
        categoryIDsByPayee[Self.normalized(payee)] ?? []
    }

    /// The same payee whatever its case, accents or spacing.
    private static func normalized(_ payee: String) -> String {
        payee
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
    }
}
