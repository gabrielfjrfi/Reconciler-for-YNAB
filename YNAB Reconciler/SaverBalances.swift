import Foundation
import Networking

/// One line of the "Savers" section: a YNAB account beside the Up Savers linked to it.
nonisolated struct SaverBalance: Identifiable, Equatable, Sendable {
    enum Status: Equatable, Sendable {
        case matches
        /// Transfers not sent yet explain the whole difference.
        case matchesAfterTransfers(count: Int)
        /// Transfers already sent explain it; the balances are from before they were sent.
        case matchesAfterRefresh
        /// What is left after the transfers, always positive.
        case moreInUp(cents: Int)
        case moreInYNAB(cents: Int)
        case unlinked
    }

    let id: String
    let name: String
    /// Nil for an unlinked Saver.
    let balances: AccountBalances?
    let status: Status
    /// How many Savers the line adds together.
    var saverCount = 1
}

/// The balance lines as the Reconcile screen shows them: a line of its own only for a Saver that
/// doesn't simply match, and one line for all the rest.
nonisolated struct SaverSummary: Equatable, Sendable {
    let attention: [SaverBalance]
    let matching: [SaverBalance]

    init(_ balances: [SaverBalance]) {
        attention = balances.filter { $0.status != .matches }
        matching = balances.filter { $0.status == .matches }
    }

    /// "7 Savers match" or, beside lines that don't, "6 other Savers match". Nil when none does.
    var matchingText: String? {
        let count = matching.reduce(0) { $0 + $1.saverCount }
        guard count > 0 else { return nil }
        let other = attention.isEmpty ? "" : "other "
        return "\(count) \(other)\(count == 1 ? "Saver matches" : "Savers match")"
    }
}

/// A transfer row on the Reconcile screen, as far as the Saver's balance is concerned.
nonisolated struct SaverTransferEffect: Equatable, Sendable {
    let ynabAccountID: String
    /// The effect on the everyday account: negative for money moved to the Saver.
    let cents: Int
    let isSent: Bool
}

nonisolated enum SaverBalances {
    /// Compares each linked YNAB account with its Savers. Savers that share an account are added
    /// together, and Savers marked "Not in YNAB" are left out. Differences come first, then
    /// unlinked Savers, then those a transfer explains, then those that match.
    static func compare(directory: SaverDirectory, transfers: [SaverTransferEffect]) -> [SaverBalance] {
        let links = directory.transferLinks
        var lines: [SaverBalance] = directory.unlinkedSavers.map {
            SaverBalance(id: $0.id, name: $0.displayName, balances: nil, status: .unlinked)
        }
        for account in directory.ynabAccounts {
            let savers = directory.savers.filter { links[$0.id] == account.id }
            guard !savers.isEmpty else { continue }
            let balances = AccountBalances(
                upCents: savers.reduce(0) { $0 + $1.balanceCents },
                ynabCents: account.balanceCents
            )
            lines.append(SaverBalance(
                id: account.id,
                name: savers.map(\.displayName).joined(separator: " + "),
                balances: balances,
                status: status(
                    difference: balances.differenceCents,
                    transfers: transfers.filter { $0.ynabAccountID == account.id }
                ),
                saverCount: savers.count
            ))
        }
        return lines.sorted {
            if order($0.status) != order($1.status) { return order($0.status) < order($1.status) }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private static func status(difference: Int, transfers: [SaverTransferEffect]) -> SaverBalance.Status {
        guard difference != 0 else { return .matches }
        // Money that leaves the everyday account arrives in the Saver, hence the sign.
        let rest = difference + transfers.reduce(0) { $0 + $1.cents }
        guard rest == 0 else {
            return rest > 0 ? .moreInUp(cents: rest) : .moreInYNAB(cents: -rest)
        }
        let unsent = transfers.count { !$0.isSent }
        return unsent == 0 ? .matchesAfterRefresh : .matchesAfterTransfers(count: unsent)
    }

    private static func order(_ status: SaverBalance.Status) -> Int {
        switch status {
        case .moreInUp, .moreInYNAB: 0
        case .unlinked: 1
        case .matchesAfterTransfers, .matchesAfterRefresh: 2
        case .matches: 3
        }
    }
}
