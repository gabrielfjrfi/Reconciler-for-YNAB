import Foundation
import Networking
import TransactionKit

/// The Saver a payment of interest was paid into, and the YNAB account it belongs in.
nonisolated struct InterestSource: Equatable, Sendable {
    let saverID: String
    /// The Saver's name as Up shows it.
    let saverName: String
    let ynabAccountID: String
    let ynabAccountName: String

    /// The title of the payment's row: "Holiday interest".
    var title: String { "\(saverName) interest" }
}

/// What was read about Saver interest: the payments in Up, and the entries of the YNAB accounts
/// they belong in.
nonisolated struct SaverInterestReading: Equatable, Sendable {
    /// Up account ID of each Saver with interest to its payments.
    var payments: [String: [UpTransaction]] = [:]
    /// YNAB account ID to its entries. They go further back than the period, for suggestions.
    private(set) var entries: [String: [YNABTransaction]] = [:]

    init(payments: [String: [UpTransaction]] = [:], entries: [String: [YNABTransaction]] = [:]) {
        self.payments = payments
        self.entries = entries
    }

    /// The Up id of every payment read, whatever became of it.
    var paymentIDs: Set<String> {
        Set(payments.values.joined().map(\.id))
    }

    /// Replaces the entries from `since` on, for the accounts read before.
    mutating func update(with latest: [String: [YNABTransaction]], since: LocalDate) {
        for (accountID, known) in entries {
            guard let latest = latest[accountID] else { continue }
            let ids = Set(latest.map(\.id))
            entries[accountID] = known.filter { $0.date < since && !ids.contains($0.id) } + latest
        }
    }
}

/// The interest that the current Saver links cover, compared with YNAB. It never touches the
/// reconciliation of the everyday account (SPEC.md §12).
nonisolated struct SaverInterestOutcome: Equatable, Sendable {
    struct Payment: Equatable, Sendable {
        let transaction: UpTransaction
        let source: InterestSource
    }

    private(set) var payments: [String: Payment] = [:]
    private(set) var matched: [InterestMatch] = []
    private(set) var corrections: [AmountCorrection] = []
    private(set) var missing: [String] = []
    /// The category that past interest of each YNAB account suggests, when it has only one Saver.
    private(set) var usualCategoryIDs: [String: [String]] = [:]
    /// The YNAB accounts with more than one Saver.
    private(set) var sharedAccountIDs: Set<String> = []

    static let none = SaverInterestOutcome()

    private init() {}

    /// `entriesSince` is the first day whose entries can match; older ones only suggest categories.
    init(
        reading: SaverInterestReading,
        directory: SaverDirectory,
        entriesSince: LocalDate,
        parameters: ReconciliationParameters
    ) {
        let linked = Dictionary(grouping: directory.linkedSavers, by: \.ynabAccountID)
        for (accountID, savers) in linked.sorted(by: { $0.key < $1.key }) {
            // An account linked since the last refresh hasn't been read.
            guard let entries = reading.entries[accountID] else { continue }
            var interest: [UpTransaction] = []
            for link in savers {
                let source = InterestSource(
                    saverID: link.saver.id,
                    saverName: link.saver.displayName,
                    ynabAccountID: accountID,
                    ynabAccountName: directory.ynabAccountName(id: accountID) ?? link.saver.displayName
                )
                for transaction in reading.payments[link.saver.id] ?? [] {
                    payments[transaction.id] = Payment(transaction: transaction, source: source)
                    interest.append(transaction)
                }
            }
            let result = SaverInterest.match(
                up: interest,
                ynab: entries.filter { $0.date >= entriesSince },
                tolerance: parameters.tolerance,
                amendTolerance: parameters.amendToleranceCents,
                amendDays: parameters.amendDays,
                sentIDs: parameters.sentIDs
            )
            matched += result.matched
            corrections += result.corrections
            missing += result.missing
            if savers.count == 1 {
                usualCategoryIDs[accountID] = Self.usualCategoryIDs(
                    entries: entries,
                    matchedIDs: Set(result.matched.map(\.ynabID))
                )
            } else {
                sharedAccountIDs.insert(accountID)
            }
        }
    }

    /// The category of the latest entry called interest, then of the latest one that is interest
    /// according to Up.
    private static func usualCategoryIDs(entries: [YNABTransaction], matchedIDs: Set<String>) -> [String] {
        func latest(where isIncluded: (YNABTransaction) -> Bool) -> YNABTransaction? {
            // The last of two entries on one day counts as the later one.
            entries.filter(isIncluded).enumerated()
                .max { ($0.element.date, $0.offset) < ($1.element.date, $1.offset) }?
                .element
        }
        let named = latest {
            $0.milliunits > 0
                && $0.transferAccountID == nil
                && $0.subtransactions.isEmpty
                && $0.payeeName.range(of: "interest", options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
        return [named, latest { matchedIDs.contains($0.id) }].compactMap { $0?.categoryID }
    }
}

nonisolated extension LocalDate {
    func adding(days: Int) -> LocalDate {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let start = calendar.date(from: DateComponents(year: year, month: month, day: day))!
        let parts = calendar.dateComponents([.year, .month, .day], from: calendar.date(byAdding: .day, value: days, to: start)!)
        return try! LocalDate(year: parts.year!, month: parts.month!, day: parts.day!)
    }
}

extension ActionRow {
    /// The main screen's one row for all the interest still to enter.
    static let interestID = "saver-interest"

    static func interest(_ payments: [ActionRow]) -> ActionRow? {
        guard let latest = payments.map(\.date).max() else { return nil }
        let sources = payments.compactMap(\.interest)
        let isOneSaver = Set(sources.map(\.saverID)).count == 1
        return ActionRow(
            id: interestID,
            kind: .add,
            title: isOneSaver ? sources[0].title : "Saver interest",
            detail: "Money in",
            date: latest,
            balanceEffectCents: payments.reduce(0) { $0 + $1.balanceEffectCents },
            isSendable: true,
            payments: payments
        )
    }

    /// "3 Savers", for interest from more than one.
    var saverCountText: String? {
        let count = Set(payments.compactMap(\.interest?.saverID)).count
        return count > 1 ? "\(count) Savers" : nil
    }
}
