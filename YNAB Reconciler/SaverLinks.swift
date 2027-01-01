import Foundation
import Networking
import TransactionKit

/// What the person chose for one Up Saver.
nonisolated enum SaverLink: Codable, Equatable, Sendable {
    /// Moves to and from the Saver are transfers to this YNAB account.
    case ynabAccount(id: String)
    /// The plan doesn't track this Saver, so its moves ask for a category.
    case notInYNAB
}

/// Keeps the Saver links of the current YNAB plan in `UserDefaults`. They are not secret.
nonisolated struct SaverLinksStore {
    static let key = "saverLinks"
    private static let version = 1

    private struct Stored: Codable {
        let version: Int
        let planID: String
        let links: [String: SaverLink]
    }

    let defaults: UserDefaults

    /// Empty when nothing is stored, when it can't be read, or when it belongs to another plan.
    func load(planID: String) -> [String: SaverLink] {
        guard let data = defaults.data(forKey: Self.key),
              let stored = try? JSONDecoder().decode(Stored.self, from: data),
              stored.version == Self.version,
              stored.planID == planID else { return [:] }
        return stored.links
    }

    func save(_ links: [String: SaverLink], planID: String) {
        let stored = Stored(version: Self.version, planID: planID, links: links)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        defaults.set(data, forKey: Self.key)
    }
}

/// How the app treats an Up transaction that has another Up account behind it.
nonisolated enum SaverMove: Equatable, Sendable {
    /// Sent as a transfer to this YNAB account.
    case linked(ynabAccountID: String)
    /// Can't be sent until the Saver is linked.
    case unlinkedSaver(name: String)
    /// Like any other transaction.
    case ordinary
}

/// Both account lists and the links between them: decides which moves are Saver moves.
nonisolated struct SaverDirectory: Equatable, Sendable {
    /// The Up account being reconciled; empty for "All accounts".
    var upAccountID = ""
    /// The YNAB account being reconciled.
    var ynabAccountID = ""
    var upAccounts: [UpAccountSummary] = []
    var ynabAccounts: [YNABAccountSummary] = []
    var links: [String: SaverLink] = [:]

    /// The Savers next to the selected account. One Up token can list a person's own accounts
    /// and the joint ones, so only those with the same ownership count.
    var savers: [UpAccountSummary] {
        guard let selected = upAccounts.first(where: { $0.id == upAccountID }) else { return [] }
        return upAccounts.filter {
            $0.accountType == "SAVER"
                && $0.id != selected.id
                && $0.ownershipType == selected.ownershipType
        }
    }

    /// The YNAB accounts a Saver can be linked to. Tracking accounts are left out, because YNAB
    /// needs a category for a transfer to one. The client already drops closed accounts.
    var eligibleYNABAccounts: [YNABAccountSummary] {
        ynabAccounts.filter { $0.onBudget && $0.transferPayeeID != nil && $0.id != ynabAccountID }
    }

    /// Up account ID to YNAB account ID, for the links that can be used now.
    var transferLinks: [String: String] {
        guard !upAccountID.isEmpty else { return [:] }
        let eligible = Set(eligibleYNABAccounts.map(\.id))
        return links.compactMapValues { link in
            guard case let .ynabAccount(id) = link, eligible.contains(id) else { return nil }
            return id
        }
    }

    /// The Savers next to the selected account with a link that can be used now. `transferLinks`
    /// can also hold links of Savers that Up doesn't list any more, or of the other ownership.
    var linkedSavers: [(saver: UpAccountSummary, ynabAccountID: String)] {
        let links = transferLinks
        return savers.compactMap { saver in links[saver.id].map { (saver, $0) } }
    }

    /// YNAB account ID to the payee that makes a transaction a transfer to it.
    var transferPayeeIDs: [String: String] {
        Dictionary(
            eligibleYNABAccounts.compactMap { account in account.transferPayeeID.map { (account.id, $0) } },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// The Savers whose moves can't be sent yet.
    var unlinkedSavers: [UpAccountSummary] {
        savers.filter { move(to: $0.id) == .unlinkedSaver(name: $0.displayName) }
    }

    func ynabAccountName(id: String) -> String? {
        ynabAccounts.first { $0.id == id }?.name
    }

    /// Classifies a transaction by the other Up account it names, if any.
    func move(to transferAccountID: String?) -> SaverMove {
        guard !upAccountID.isEmpty, let transferAccountID else { return .ordinary }
        if let ynabAccountID = transferLinks[transferAccountID] {
            return .linked(ynabAccountID: ynabAccountID)
        }
        if links[transferAccountID] == .notInYNAB { return .ordinary }
        if let saver = savers.first(where: { $0.id == transferAccountID }) {
            return .unlinkedSaver(name: saver.displayName)
        }
        return .ordinary
    }

    /// Up account ID to YNAB account ID for unlinked Savers whose name fits exactly one eligible
    /// YNAB account, when that account fits no other Saver.
    var suggestions: [String: String] {
        let savers = savers
        let accounts = eligibleYNABAccounts
        var result: [String: String] = [:]
        for saver in unlinkedSavers {
            let matches = accounts.filter { PayeeNames.alike(saver.displayName, $0.name) }
            guard matches.count == 1, let account = matches.first else { continue }
            let rivals = savers.filter { PayeeNames.alike($0.displayName, account.name) }
            guard rivals.count == 1 else { continue }
            result[saver.id] = account.id
        }
        return result
    }
}
