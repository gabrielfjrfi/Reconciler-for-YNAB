import Foundation
import LocalAuthentication
import Networking
import Observation
import TransactionKit

struct ReconcileSettings: Equatable {
    var startDate: Date
    var ynabPlanID: String
    var ynabAccountID: String
    var upAccountID: String
    var partnerHandles: String
    /// A joint account: nobody repays a half, so the partner settings are ignored.
    var sharedAccount: Bool
    var tolerance: Int
    var reimbursementWindow: Int
    var settleWindow: Int
    var amendToleranceCents: Int
    var amendDays: Int
    var scoreFloor: Int
    var shortlistSize: Int
    var heldStatus: String
    var dryRun: Bool
    /// Whether a transfer sent as cleared gets its Saver side cleared too. Nil: not asked yet.
    var clearSaverSide: Bool?
    /// Whether the app reads and offers the interest paid into Savers. Nil: not asked yet.
    var saverInterest: Bool?

    static func defaults(calendar: Calendar = .current) -> ReconcileSettings {
        let now = Date()
        let components = calendar.dateComponents([.year, .month], from: now)
        let monthStart = calendar.date(from: components) ?? now
        return ReconcileSettings(
            startDate: monthStart,
            ynabPlanID: "",
            ynabAccountID: "",
            upAccountID: "",
            partnerHandles: "",
            sharedAccount: false,
            tolerance: 7,
            reimbursementWindow: 14,
            settleWindow: 30,
            amendToleranceCents: 100,
            amendDays: 3,
            scoreFloor: 25,
            shortlistSize: 5,
            heldStatus: "cleared",
            dryRun: false,
            clearSaverSide: nil,
            saverInterest: nil
        )
    }

    /// The settings on the Advanced screen that decide how entries are matched.
    private static let matching: [WritableKeyPath<ReconcileSettings, Int>] = [
        \.tolerance, \.reimbursementWindow, \.settleWindow,
        \.amendToleranceCents, \.amendDays, \.scoreFloor, \.shortlistSize
    ]

    var usesDefaultMatching: Bool {
        let defaults = Self.defaults()
        return Self.matching.allSatisfy { self[keyPath: $0] == defaults[keyPath: $0] }
    }

    mutating func resetMatching() {
        let defaults = Self.defaults()
        for setting in Self.matching {
            self[keyPath: setting] = defaults[keyPath: setting]
        }
    }

    var partners: [String] {
        partnerHandles
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
}

struct TransactionDraft: Equatable {
    var payee: String
    var categoryID: String?
    var categoryName: String?
}

nonisolated struct AccountBalances: Equatable, Sendable {
    let upCents: Int
    let ynabCents: Int

    var differenceCents: Int {
        upCents - ynabCents
    }
}

extension Money {
    /// The amount as the app writes it everywhere: the sign, then `$`, then the engine's
    /// formatting of the magnitude ("-$320.50", "$320.50").
    var dollars: String {
        "\(cents < 0 ? "-" : "")$\(Money(cents: abs(cents)).formatted)"
    }

    /// `dollars` with a plus sign for money coming in, for entries still to be made.
    var signedDollars: String {
        cents > 0 ? "+\(dollars)" : dollars
    }

    /// `dollars` for use inside a sentence: a word joiner keeps the minus sign on the same line
    /// as its amount when the text wraps.
    var dollarsInText: String {
        dollars.replacingOccurrences(of: "-$", with: "-\u{2060}$")
    }
}

/// A YNAB entry as shown on a detail screen; every field comes from the YNAB transaction.
struct YNABEntry: Equatable {
    let date: LocalDate
    let payee: String
    let category: String?
    /// What YNAB holds now, as reported by the engine.
    let cents: Int
}

/// The Up repayment behind a "Repaid half" correction.
struct RepaymentInfo: Equatable {
    let date: LocalDate
    let description: String
    let cents: Int
}

/// Why the engine proposed an amount correction.
enum AmendCause: Equatable {
    /// YNAB is within the amend tolerance of Up's amount.
    case typo
    /// The Up transaction was held when it was entered, then settled for another amount.
    case settledDifferently(heldCents: Int)
    /// A partner repaid half of a bill that YNAB holds at full price.
    case repaidHalf(RepaymentInfo)
    /// A partner repaid the whole of a bill that YNAB holds at full price.
    case repaidInFull(RepaymentInfo)

    var shortLabel: String {
        switch self {
        case .typo: "Probably a typo"
        case .settledDifferently: "Settled differently"
        case .repaidHalf: "Partner repaid half"
        case .repaidInFull: "Partner repaid in full"
        }
    }
}

struct AmendDetail: Equatable {
    let cause: AmendCause
    /// What YNAB should hold, per Up.
    let correctedCents: Int
    let differenceCents: Int

    /// What YNAB holds now, as reported by the engine.
    var currentCents: Int { correctedCents - differenceCents }

    /// The fix in a few words, for the row in the list.
    var shortInstruction: String {
        if case .repaidInFull = cause {
            return "Delete it in YNAB, or set it to $0.00"
        }
        return "Change \(Money(cents: currentCents).dollarsInText) to \(Money(cents: correctedCents).dollarsInText) in YNAB"
    }
}

/// What an `.add` row shows when it moves money to or from a Saver.
enum SaverTransfer: Equatable {
    /// Sent as a transfer to this YNAB account; needs no category.
    case linked(ynabAccountID: String, accountName: String)
    /// Can't be sent until the Saver is linked.
    case unlinkedSaver(name: String)
}

/// The app's question when Up's kind of account and the "Shared account" setting disagree.
enum SharedAccountQuestion: Equatable {
    /// Up says the account is joint and the setting is off.
    case turnOn(accountName: String)
    /// Up says the account is personal and the setting is on.
    case turnOff(accountName: String)
}

struct ActionRow: Identifiable, Equatable {
    enum Kind: Equatable {
        case add
        case share
        case amend
        case query
    }

    let id: String
    let kind: Kind
    let title: String
    let detail: String
    let date: LocalDate
    let balanceEffectCents: Int
    let isSendable: Bool
    /// Set for an `.add` row that moves money to or from a Saver.
    var transfer: SaverTransfer?
    /// The YNAB entry, for `.amend` and `.query` rows.
    var ynabEntry: YNABEntry?
    /// The current and corrected amounts and the cause, for `.amend` rows.
    var amend: AmendDetail?
    /// The transfer that paid for this purchase, for a purchase covered from a Saver.
    var cover: CoverInfo?
    /// Set for a payment of Saver interest, to enter or to correct. It isn't an engine row.
    var interest: InterestSource?
    /// On the main screen's one row for interest, the payments it stands for.
    var payments: [ActionRow] = []

    /// The row and, for a covered purchase, its cover: they are ticked and unticked together.
    var entryIDs: Set<String> {
        Set([id, cover?.upID].compactMap { $0 })
    }

    /// What the whole row moves on the everyday account.
    var totalEffectCents: Int {
        balanceEffectCents + (cover?.cents ?? 0)
    }

    /// What happened, in words, for `.amend` rows.
    var whatHappened: String? {
        guard let amend else { return nil }
        let current = Money(cents: amend.currentCents).dollarsInText
        let corrected = Money(cents: amend.correctedCents).dollarsInText
        switch amend.cause {
        case .typo:
            return "Up has \(corrected) for \(title), but YNAB has \(current). It's probably a typo."
        case let .settledDifferently(heldCents):
            return "\(title) was pending at \(Money(cents: heldCents).dollarsInText), then settled at \(corrected). YNAB still has \(current)."
        case let .repaidHalf(repayment):
            let paid = Money(cents: repayment.cents).dollarsInText
            return "\(repayment.description) repaid \(paid) on \(repayment.date.fullText), half of \(title). Your half is \(corrected), but YNAB still has the full \(current)."
        case let .repaidInFull(repayment):
            let paid = Money(cents: repayment.cents).dollarsInText
            return "\(repayment.description) repaid \(paid) on \(repayment.date.fullText), the full price of \(title). It cost you nothing in the end, but YNAB still has \(current)."
        }
    }

    /// Which YNAB entry to change and how, for `.amend` rows.
    var whatToDo: String? {
        guard let amend else { return nil }
        let current = Money(cents: amend.currentCents).dollarsInText
        let corrected = Money(cents: amend.correctedCents).dollarsInText
        let payee = ynabEntry.map { $0.payee.isEmpty ? "No payee" : $0.payee } ?? title
        let entry = "the \(payee) entry dated \((ynabEntry?.date ?? date).fullText)"
        if case .repaidInFull = amend.cause {
            return "In YNAB, delete \(entry) for \(current), or change its amount to \(corrected)."
        }
        // Everything else is in the everyday account; interest isn't.
        let place = interest.map { "In YNAB, in \($0.ynabAccountName)," } ?? "In YNAB,"
        return "\(place) change the amount of \(entry) from \(current) to \(corrected)."
    }
}

struct ActionGroup: Identifiable, Equatable {
    enum ID: String, CaseIterable {
        case add
        case share
        case amend
        case query
        case sent
    }

    let id: ID
    let title: String
    let explanation: String
    let rows: [ActionRow]
    let subtotalCents: Int
}

struct ReviewRow: Identifiable, Equatable {
    let id: String
    let date: LocalDate
    let payee: String
    let category: String
    let cents: Int
    /// The Saver that paid for a covered purchase, and the entry its transfer is sent as.
    var coveredFrom: String?
    var coverID: String?
    /// For a transfer, the YNAB account on the other side.
    var saverAccount: ReviewAccount?
    /// The YNAB account the entry is made in, when it isn't the everyday one.
    var madeIn: ReviewAccount?
}

/// A YNAB account in the review, by its exact name in YNAB.
struct ReviewAccount: Equatable {
    let id: String
    let name: String
}

/// How much one YNAB account will move by.
struct ReviewMovement: Identifiable, Equatable {
    let id: String
    let title: String
    let cents: Int
}

struct SendReview: Identifiable, Equatable {
    let id: UUID
    /// What the person confirms. A covered purchase and its cover are one row.
    let rows: [ReviewRow]
    let payloadJSON: String
    let prepared: PreparedSend
    /// The plan and account the review was built for.
    var planID = ""
    var accountID = ""
    /// One per entry in the request, in the same order.
    var entries: [ReviewRow] = []
    /// The everyday account's name in YNAB, when it is known.
    var accountName: String?
    /// What was asked for, in the order of `entries`, so the request can be rebuilt.
    var selections: [SendSelection] = []
    /// Rows taken out because YNAB changed since the last refresh.
    var removed: [RemovedRow] = []
    /// An earlier send had an unclear answer, so nothing here may say that nothing was sent.
    var mayHaveBeenSent = false

    /// The review list's header: "1 transaction", "2 transactions".
    var countLabel: String {
        Self.transactionCount(rows.count)
    }

    /// How many removed rows are in YNAB now, with the same amount or another one.
    var alreadyInYNABCount: Int {
        removed.count { $0.reason != .changed }
    }

    /// What the everyday account will move by. Nil at $0.00.
    var everydayMovement: ReviewMovement? {
        let cents = entries.reduce(0) { $0 + ($1.madeIn == nil ? $1.cents : 0) }
        guard cents != 0 else { return nil }
        let name = accountName.map { "YNAB \($0)" } ?? "YNAB"
        return ReviewMovement(id: accountID, title: "\(name) will move", cents: cents)
    }

    /// What each Saver account will move by, in the order of the entries. YNAB makes the other
    /// side of a transfer itself, with the opposite sign. Interest is made there as it is.
    var saverMovements: [ReviewMovement] {
        var accounts: [ReviewAccount] = []
        var cents: [String: Int] = [:]
        for entry in entries {
            guard let account = entry.madeIn ?? entry.saverAccount else { continue }
            if cents[account.id] == nil { accounts.append(account) }
            cents[account.id, default: 0] += entry.madeIn == nil ? -entry.cents : entry.cents
        }
        return accounts.compactMap { account in
            guard let moved = cents[account.id], moved != 0 else { return nil }
            return ReviewMovement(id: account.id, title: "\(account.name) will move", cents: moved)
        }
    }

    /// Whether a transfer in the request will be sent as cleared.
    var hasClearedTransfer: Bool {
        prepared.request.transactions.contains(where: \.isClearedTransfer)
    }

    var hasMovements: Bool {
        everydayMovement != nil || !saverMovements.isEmpty
    }

    var noticeTitle: String {
        let count = alreadyInYNABCount
        guard count > 0 else { return "The list has changed" }
        return "\(Self.transactionCount(count)) \(count == 1 ? "is" : "are") already in YNAB"
    }

    /// Why rows were taken out, which half when it was only one of a covered purchase, and that
    /// nothing has gone to YNAB yet when that is certain.
    var noticeText: String {
        let reason = switch (alreadyInYNABCount, mayHaveBeenSent) {
        case (0, _): "Something changed in YNAB after your last refresh."
        case (1, false): "It was added after your last refresh, so it won't be sent again."
        case (_, false): "They were added after your last refresh, so they won't be sent again."
        case (1, true): "It's in YNAB now, so it won't be sent again."
        case (_, true): "They're in YNAB now, so they won't be sent again."
        }
        let halves = removed.compactMap { removed -> String? in
            guard let other = rows.first(where: { $0.id == removed.otherHalfID }) else { return nil }
            return "Only \u{201C}\(removed.row.payee)\u{201D} was taken out. \u{201C}\(other.payee)\u{201D} is still in the list."
        }
        let ending = mayHaveBeenSent ? [] : ["Nothing has been sent yet."]
        return ([reason] + halves + ending).joined(separator: " ")
    }

    static func transactionCount(_ count: Int) -> String {
        "\(count) \(count == 1 ? "transaction" : "transactions")"
    }
}

/// A row taken out of the review by the check just before sending.
struct RemovedRow: Identifiable, Equatable {
    enum Reason: Equatable {
        case alreadyInYNAB
        /// YNAB has an entry for it with another amount.
        case differentAmount
        /// It can't be sent as it was, for another reason.
        case changed
    }

    let row: ReviewRow
    let reason: Reason
    /// The other half of a covered purchase, when only this one was taken out.
    var otherHalfID: String?

    var id: String { row.id }

    /// The extra line under the row, when "Already in YNAB" doesn't say it all.
    var note: String? {
        switch reason {
        case .alreadyInYNAB: nil
        case .differentAmount: "In YNAB with a different amount. See the list."
        case .changed: "Changed after YNAB was checked. See the list."
        }
    }
}

/// What an unclear answer from YNAB left in doubt: the entries sent, and what YNAB held before.
/// Matching can't tell whether an entry is the one just sent or an equal one, but an entry that
/// wasn't there before the first attempt can.
struct UnresolvedSend {
    /// What YNAB holds now of what was sent.
    struct Arrivals: Equatable {
        var upIDs: Set<String> = []
        /// The other side of each transfer sent as cleared; nil when YNAB doesn't name it.
        var saverSideIDs: [String?] = []
    }

    struct Entry {
        /// The Up transactions behind the entry.
        let sourceIDs: [String]
        let transaction: YNABCreateTransaction
        /// For a transfer, the YNAB account on the other side.
        let transferAccountID: String?
        /// Entries that can't be this one: there before its first attempt, or another one sent.
        var knownYNABIDs: Set<String>

        func fits(_ found: YNABTransaction) -> Bool {
            guard !knownYNABIDs.contains(found.id),
                  found.date == transaction.date,
                  found.milliunits == transaction.amount else { return false }
            if transaction.payeeID != nil {
                return transferAccountID != nil && found.transferAccountID == transferAccountID
            }
            return found.categoryID == transaction.categoryID
        }
    }

    let planID: String
    let accountID: String
    private(set) var entries: [Entry] = []

    init(planID: String, accountID: String) {
        self.planID = planID
        self.accountID = accountID
    }

    /// A repeated attempt keeps the entry of the first one, with what YNAB held before it.
    mutating func add(_ entry: Entry) {
        guard !entries.contains(where: {
            $0.sourceIDs == entry.sourceIDs && $0.transaction == entry.transaction
        }) else { return }
        entries.append(entry)
    }

    /// Takes out the entries YNAB holds now and returns them. `ynab` has the entries of each account
    /// read: an entry has arrived only in the account it was sent to, and an account that wasn't
    /// read says nothing. One to one: an equal payee goes first, then the YNAB id.
    mutating func takeArrivals(in ynab: [String: [YNABTransaction]]) -> Arrivals {
        var possible: [(otherPayee: Int, ynabID: String, index: Int)] = []
        for (index, entry) in entries.enumerated() {
            for found in ynab[entry.transaction.accountID] ?? [] where entry.fits(found) {
                let samePayee = found.payeeName == entry.transaction.payeeName
                possible.append((samePayee ? 0 : 1, found.id, index))
            }
        }
        let saverSides = Dictionary(ynab.values.joined().map { ($0.id, $0.transferTransactionID) }, uniquingKeysWith: { first, _ in first })
        var arrivals = Arrivals()
        var usedYNABIDs: Set<String> = []
        for pair in possible.sorted(by: <) {
            let entry = entries[pair.index]
            guard !usedYNABIDs.contains(pair.ynabID),
                  arrivals.upIDs.isDisjoint(with: entry.sourceIDs) else { continue }
            usedYNABIDs.insert(pair.ynabID)
            arrivals.upIDs.formUnion(entry.sourceIDs)
            if entry.transaction.isClearedTransfer {
                arrivals.saverSideIDs.append(saverSides[pair.ynabID] ?? nil)
            }
        }
        entries.removeAll { !arrivals.upIDs.isDisjoint(with: $0.sourceIDs) }
        for index in entries.indices {
            entries[index].knownYNABIDs.formUnion(usedYNABIDs)
        }
        return arrivals
    }
}

nonisolated extension YNABCreateTransaction {
    /// A transfer whose other side YNAB will leave uncleared, although this one is cleared.
    var isClearedTransfer: Bool {
        payeeID != nil && cleared == "cleared"
    }
}

enum YNABSignInState: Equatable {
    case signedOut
    /// `expiresAt` is nil for a personal access token entered in a Debug build. With a refresh
    /// token held the session stays signed in after `expiresAt`, because it renews itself.
    case signedIn(expiresAt: Date?)
    /// A token is held, its expiry has passed, and there is no refresh token to renew it.
    case expired
}

/// The screens of the guided setup, in order.
enum SetupStep: Int, CaseIterable, Comparable {
    case welcome
    case up
    case ynab
    case ynabPlan
    case ynabAccount
    case upAccount
    case done

    static func < (lhs: SetupStep, rhs: SetupStep) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// The three lists offered by setup and by Settings.
enum AccountPickerKind: Equatable {
    case ynabPlan
    case ynabAccount
    case upAccount
}

/// One row of a setup or Settings list.
struct PickerOption: Identifiable, Equatable {
    /// "All accounts" in the Up list.
    static let allUpAccountsID = ""

    let id: String
    let name: String
    let balanceCents: Int?
    /// Up's `accountType`, used to preselect the single transactional account.
    var upAccountType: String?
}

/// A setup or picker failure, worded for the person using the app.
struct SetupError: Error, Equatable {
    let message: String
    /// False when retrying cannot help, such as a rejected Up token.
    let isRetryable: Bool
}

enum RefreshProgress: Equatable {
    case connecting
    case fetchingUp(pages: Int, transactions: Int)
    case reconciling(up: Int, ynab: Int)
    case comparing(ReconciliationProgress)
    case cancelling

    var message: String {
        switch self {
        case .connecting:
            return "Connecting to Up and YNAB…"
        case let .fetchingUp(pages, transactions):
            return "Fetching Up — \(transactions) transactions across \(pages) pages"
        case let .reconciling(up, ynab):
            return "Preparing to compare \(up) Up and \(ynab) YNAB transactions…"
        case let .comparing(progress):
            let units = progress.totalUnits > 0
                ? " — \(progress.completedUnits) of \(progress.totalUnits)"
                : ""
            return "\(progress.pass.rawValue) — \(progress.percentComplete)%\(units)"
        case .cancelling:
            return "Cancelling refresh…"
        }
    }

    var percentComplete: Int? {
        guard case let .comparing(progress) = self else { return nil }
        return progress.percentComplete
    }
}

@MainActor
@Observable
final class ReconcileViewModel {
    private struct RefreshOutput: Sendable {
        let up: [UpTransaction]
        let ynab: [YNABTransaction]
        /// Older entries of the same account, for category suggestions only.
        let history: [YNABTransaction]
        let categories: YNABCategoryList
        /// Empty when they couldn't be read.
        let categoryBalances: [String: YNABCategoryBalance]
        let payees: [String]
        let upAccounts: [UpAccountSummary]
        let ynabAccounts: [YNABAccountSummary]
        let accountBalances: AccountBalances
        let reconciliation: Reconciliation
        /// Nil when it couldn't be read; empty when there was nothing to read.
        let interest: SaverInterestReading?
    }

    /// What YNAB holds after a send.
    private struct YNABReading {
        /// The entries of the everyday account and of those with interest, by account.
        let entries: [String: [YNABTransaction]]
        let accounts: [YNABAccountSummary]
    }

    private enum RefreshFailure: Error {
        case overallTimeout
        /// YNAB rejected the token; Up's `invalidToken` stays a `NetworkError`.
        case ynabUnauthorized
    }

    /// Why a YNAB call could not get a usable access token.
    private enum YNABTokenFailure: Error {
        /// No token, an expired one with nothing to renew it, or the relay rejected the renewal.
        case signInRequired
        /// The relay or YNAB could not be reached; everything is kept for the next attempt.
        case renewalUnavailable

        var message: String {
            switch self {
            case .signInRequired: ReconcileViewModel.signInRequiredMessage
            case .renewalUnavailable: ReconcileViewModel.renewalUnavailableMessage
            }
        }
    }

    nonisolated static let signInRequiredMessage = "Sign in to YNAB to continue."
    nonisolated static let renewalUnavailableMessage = "Couldn't renew the YNAB sign-in. Check your connection and try again."
    nonisolated static let sendNeededRenewalMessage = "YNAB sign-in needed renewing. Nothing was sent. Try again."

    nonisolated static let checkFailedMessage = "Couldn't check YNAB first. Nothing was sent. Try again."
    nonisolated static let nothingSentMessage = "Nothing was sent. Try again in a moment."
    nonisolated static let maybeSentMessage = "YNAB may have received these. Tap Send to check again: anything already there won't be sent twice."
    nonisolated static let notInYNABYetMessage = "YNAB doesn't show these yet. Tap Send to try again: the app checks first."

    nonisolated static let logNotSavedMessage = "YNAB accepted the transactions, but duplicate protection could not be saved. Do not send them again."

    nonisolated static let saverSideNotClearedMessage = "Sent. The Saver side couldn't be marked as cleared, so do that in YNAB."

    nonisolated static let interestNotCheckedMessage = "Couldn't check Saver interest. Pull down to try again."

    private enum DefaultsKey {
        static let startDate = "reconcileStartDate"
        static let partners = "splitPartnerHandles"
        static let sharedAccount = "sharedAccount"
        static let sharedAccountAnsweredFor = "sharedAccountAnsweredFor"
        static let tolerance = "reconcileTolerance"
        static let reimbursementWindow = "reimbursementWindow"
        static let settleWindow = "settleWindow"
        static let amendTolerance = "amendToleranceCents"
        static let amendDays = "amendDays"
        static let scoreFloor = "scoreFloor"
        static let shortlistSize = "shortlistSize"
        static let heldStatus = "heldStatus"
        static let dryRun = "dryRun"
        static let clearSaverSide = "clearSaverSide"
        static let saverInterest = "saverInterest"
        static let lastRefresh = "lastRefresh"
        static let ynabTokenExpiresAt = "ynabTokenExpiresAt"
        static let ynabPlanName = "ynabPlanName"
        static let ynabAccountName = "ynabAccountName"
        static let upAccountName = "upAccountName"
        static let setupWelcomeDone = "setupWelcomeDone"
        static let setupUpAccountChosen = "setupUpAccountChosen"
    }

    var reconciliation: Reconciliation?
    var accountBalances: AccountBalances?
    var categories: [YNABCategoryGroup] = []
    /// YNAB's "Ready to Assign", offered only for money coming in.
    private(set) var readyToAssign: YNABCategory?
    /// What YNAB says each category has left this month, by category id. Empty when it
    /// couldn't be read. In memory only.
    private(set) var categoryBalances: [String: YNABCategoryBalance] = [:]
    var payees: [String] = []
    var settings: ReconcileSettings
    var upToken = ""
    var ynabToken = ""
    var isRefreshing = false
    var refreshProgress: RefreshProgress?
    var lastRefreshDate: Date?
    var statusMessage: String?
    var balanceWarning: String?
    var drafts: [String: TransactionDraft] = [:]
    var selectedRowIDs: Set<String> = []
    var pushedLog: [String: Date] = [:]
    var pushedLogNeedsReset = false
    var review: SendReview?
    var isSending = false
    /// True while YNAB is read again, just before and just after sending.
    private(set) var isCheckingYNAB = false
    /// True while the review asks whether to clear the Saver side of transfers.
    var isAskingAboutSaverSide = false
    /// What the review shows once everything in it has arrived, until the person closes it.
    private(set) var sendResult: SendResult?
    /// Goes up each time a send closes the review.
    private(set) var completedSendCount = 0
    var sendResultMessage: String?
    /// The start date used by the last successful refresh; the caption describes those results.
    private(set) var reconciledStartDate: Date?
    /// The start date of the results on screen. Kept when a later refresh fails.
    private var resultsStartDate: Date?
    /// Every account Up and YNAB listed at the last refresh.
    private(set) var upAccounts: [UpAccountSummary] = []
    private(set) var ynabAccounts: [YNABAccountSummary] = []
    /// Up account ID to the person's choice, for the current YNAB plan.
    private(set) var saverLinks: [String: SaverLink] = [:]
    /// The Up accounts whose shared-account question has been answered.
    private var sharedAccountAnsweredFor: Set<String> = []
    /// When the OAuth token stops working; nil for a personal access token.
    private(set) var ynabTokenExpiresAt: Date?
    /// Renews the access token through the relay. Lives in the Keychain, never in `UserDefaults`.
    private var ynabRefreshToken = ""
    /// Display names for the selected plan and accounts; IDs stay in `settings`.
    private(set) var ynabPlanName: String?
    private(set) var ynabAccountName: String?
    private(set) var upAccountName: String?
    /// True for the "Try with sample data" model: bundled fixtures, nothing is ever sent.
    let isSampleMode: Bool
    /// True when the Up token is the App Review token, so Up data is the built-in demo.
    var isUsingReviewDemo: Bool { ReviewDemo.isReviewToken(upToken) }

    /// The 1st of the month the model last applied automatically.
    private var automaticStartDate: Date
    private var upTransactions: [UpTransaction] = []
    private var ynabTransactions: [YNABTransaction] = []
    /// The interest paid into Savers, with the entries of their YNAB accounts, and what came of
    /// comparing them. Apart from the two lists above: none of it reaches the engine.
    private var interestReading = SaverInterestReading()
    private var interestOutcome = SaverInterestOutcome.none
    /// How each payee is usually categorised. Never reaches the engine.
    private(set) var categoryHabits = CategoryHabits.none
    private var splitDecisions: [String: SplitDecision] = [:]
    /// The entries of an unclear send that YNAB hasn't shown yet. In memory only.
    @ObservationIgnored private var unresolvedSend: UnresolvedSend?
    private let defaults: UserDefaults
    private let credentials: any CredentialStore
    private let accountSettings: AccountSettingsStore
    private let fixtureRefresh: (@MainActor () -> Void)?
    private let pushedLogStorage: any PushedLogStorage
    private let transport: any HTTPTransport
    private let authenticator: any YNABAuthenticating
    private let tokenRelay: any YNABTokenRelaying
    /// The Face ID or passcode check before sending. Tests replace it; the app never does.
    private let confirmOwner: @MainActor () async throws -> Bool
    /// The pause before reading YNAB a second time after an unclear answer. Tests skip it.
    private let pause: @Sendable (Duration) async -> Void
    private let makeUpClient: @Sendable (String) -> any UpClientProtocol
    private let makeYNABClient: @Sendable (String) -> any YNABClientProtocol
    @ObservationIgnored private var refreshTask: Task<RefreshOutput, Error>?
    @ObservationIgnored private var refreshID: UUID?
    /// The renewal in flight, shared by every YNAB call that needs a token meanwhile.
    @ObservationIgnored private var ynabRenewal: Task<Result<String, YNABTokenFailure>, Never>?

    init(
        defaults: UserDefaults = .standard,
        credentials: any CredentialStore = KeychainCredentialStore(service: "YNABReconcile"),
        pushedLogStorage: (any PushedLogStorage)? = nil,
        transport: any HTTPTransport = URLSessionTransport(),
        authenticator: (any YNABAuthenticating)? = nil,
        tokenRelay: (any YNABTokenRelaying)? = nil,
        confirmOwner: (@MainActor () async throws -> Bool)? = nil,
        pause: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) },
        makeUpClient: (@Sendable (String) -> any UpClientProtocol)? = nil,
        makeYNABClient: (@Sendable (String) -> any YNABClientProtocol)? = nil,
        fixtureRefresh: (@MainActor () -> Void)? = nil,
        isSampleMode: Bool = false
    ) {
        self.isSampleMode = isSampleMode
        self.defaults = defaults
        self.credentials = credentials
        accountSettings = AccountSettingsStore(defaults: defaults)
        self.fixtureRefresh = fixtureRefresh
        self.transport = transport
        let tokenRelay = tokenRelay ?? YNABTokenRelay()
        self.tokenRelay = tokenRelay
        self.authenticator = authenticator ?? YNABAuthenticator(relay: tokenRelay)
        self.confirmOwner = confirmOwner ?? {
            let context = LAContext()
            context.localizedCancelTitle = String(localized: "Cancel")
            return try await context.evaluatePolicy(
                .deviceOwnerAuthentication,
                localizedReason: String(localized: "Confirm sending these transactions to YNAB")
            )
        }
        self.pause = pause
        // Setup and the Settings pickers use these; refresh and send build their own clients.
        self.makeUpClient = makeUpClient ?? { token in
            // The App Review token uses built-in demo Up data and never calls Up.
            if ReviewDemo.isReviewToken(token) {
                return ReviewUpClient()
            }
            return UpClient(token: token, httpClient: RetryingHTTPClient(transport: transport))
        }
        self.makeYNABClient = makeYNABClient ?? { token in
            YNABClient(token: token, httpClient: RetryingHTTPClient(transport: transport))
        }
        self.pushedLogStorage = pushedLogStorage ?? ((try? DiskPushedLogStorage()) ?? MemoryPushedLogStorage())
        // The start date is per-session; drop any value saved by older versions.
        defaults.removeObject(forKey: DefaultsKey.startDate)
        let loaded = Self.loadSettings(defaults: defaults, accountSettings: accountSettings)
        settings = loaded
        automaticStartDate = loaded.startDate
        lastRefreshDate = defaults.object(forKey: DefaultsKey.lastRefresh) as? Date
        ynabTokenExpiresAt = defaults.object(forKey: DefaultsKey.ynabTokenExpiresAt) as? Date
        ynabPlanName = defaults.string(forKey: DefaultsKey.ynabPlanName)
        ynabAccountName = defaults.string(forKey: DefaultsKey.ynabAccountName)
        upAccountName = defaults.string(forKey: DefaultsKey.upAccountName)
        sharedAccountAnsweredFor = Set(defaults.stringArray(forKey: DefaultsKey.sharedAccountAnsweredFor) ?? [])
        saverLinks = SaverLinksStore(defaults: defaults).load(planID: loaded.ynabPlanID)
        loadTokens()
        loadPushedLog()
    }

    // MARK: Shared account

    /// Whether Up says the chosen account is a joint (2Up) one. It names the account on the
    /// balances card and in the "No gap" line, and doesn't depend on the Shared account setting.
    var isJointUpAccount: Bool {
        !settings.upAccountID.isEmpty
            && upAccounts.first { $0.id == settings.upAccountID }?.ownershipType == "JOINT"
    }

    /// Asked once per Up account, when Up says what kind it is and the setting doesn't fit.
    var sharedAccountQuestion: SharedAccountQuestion? {
        guard !isSampleMode,
              !settings.upAccountID.isEmpty,
              !sharedAccountAnsweredFor.contains(settings.upAccountID),
              let account = upAccounts.first(where: { $0.id == settings.upAccountID }) else { return nil }
        switch (account.ownershipType, settings.sharedAccount) {
        case ("JOINT", false): return .turnOn(accountName: account.displayName)
        case ("INDIVIDUAL", true): return .turnOff(accountName: account.displayName)
        default: return nil
        }
    }

    /// Remembers that the question was answered and, with `apply`, flips the setting.
    func answerSharedAccountQuestion(apply: Bool) {
        guard sharedAccountQuestion != nil else { return }
        rememberSharedAccountAnswer()
        guard apply else { return }
        settings.sharedAccount.toggle()
        defaults.set(settings.sharedAccount, forKey: DefaultsKey.sharedAccount)
        reconcile()
    }

    private func rememberSharedAccountAnswer() {
        guard !settings.upAccountID.isEmpty else { return }
        sharedAccountAnsweredFor.insert(settings.upAccountID)
        defaults.set(sharedAccountAnsweredFor.sorted(), forKey: DefaultsKey.sharedAccountAnsweredFor)
    }

    // MARK: Savers

    var saverDirectory: SaverDirectory {
        SaverDirectory(
            upAccountID: settings.upAccountID,
            ynabAccountID: settings.ynabAccountID,
            upAccounts: upAccounts,
            ynabAccounts: ynabAccounts,
            links: saverLinks
        )
    }

    /// Saves the choices made on the Saver links screen and reconciles again.
    func setSaverLinks(_ links: [String: SaverLink]) {
        saverLinks = links
        SaverLinksStore(defaults: defaults).save(links, planID: settings.ynabPlanID)
        if reconciliation != nil {
            reconcile()
        }
    }

    /// Each Saver's balance in Up beside its YNAB account, from the last refresh.
    var saverBalances: [SaverBalance] {
        guard !isSampleMode, reconciliation != nil else { return [] }
        let transfers = entryRows.compactMap { row -> SaverTransferEffect? in
            guard case let .linked(ynabAccountID, _) = row.transfer else { return nil }
            return SaverTransferEffect(
                ynabAccountID: ynabAccountID,
                cents: row.balanceEffectCents,
                isSent: isLocked(row)
            )
        }
        // Interest arrives in the Saver without leaving the everyday account, hence the sign.
        let interest = interestPayments.filter(isLocked).compactMap { row in
            row.interest.map {
                SaverTransferEffect(ynabAccountID: $0.ynabAccountID, cents: -row.balanceEffectCents, isSent: true)
            }
        }
        return SaverBalances.compare(directory: saverDirectory, transfers: transfers + interest)
    }

    // MARK: Saver interest

    /// Asked once, when there is a linked Saver and no other question on screen.
    var asksAboutSaverInterest: Bool {
        settings.saverInterest == nil
            && !isSampleMode
            && reconciliation != nil
            && sharedAccountQuestion == nil
            && !saverDirectory.linkedSavers.isEmpty
    }

    /// Keeps the answer for good. Turning it on reads the interest straight away.
    func answerSaverInterestQuestion(turnOn: Bool) async {
        settings.saverInterest = turnOn
        persistSaverInterestAnswer()
        if turnOn { await refresh() }
    }

    /// Every payment that YNAB doesn't show, sent or not: the newest first, then by Saver.
    private var interestPayments: [ActionRow] {
        interestOutcome.missing.compactMap { id in
            interestOutcome.payments[id].map { payment in
                ActionRow(
                    id: id,
                    kind: .add,
                    title: payment.source.title,
                    detail: "Money in",
                    date: payment.transaction.date,
                    balanceEffectCents: payment.transaction.money.cents,
                    isSendable: true,
                    interest: payment.source
                )
            }
        }
        .sorted { ($1.date, $0.title, $0.id) < ($0.date, $1.title, $1.id) }
    }

    /// The payments still to enter. They are ticked and sent together.
    var interestToEnter: [ActionRow] {
        interestPayments.filter { !isLocked($0) }
    }

    private var interestCorrections: [ActionRow] {
        interestOutcome.corrections.compactMap { correction in
            guard let payment = interestOutcome.payments[correction.upID] else { return nil }
            let entry = interestReading.entries[payment.source.ynabAccountID]?.first { $0.id == correction.ynabID }
            return ActionRow(
                id: correction.upID,
                kind: .amend,
                title: payment.source.title,
                detail: AmendCause.typo.shortLabel,
                date: payment.transaction.date,
                balanceEffectCents: correction.deltaCents,
                isSendable: false,
                ynabEntry: entry.map {
                    YNABEntry(date: $0.date, payee: $0.payeeName, category: $0.categoryName, cents: correction.ynabCents)
                },
                amend: AmendDetail(
                    cause: .typo,
                    correctedCents: correction.upCents,
                    differenceCents: correction.deltaCents
                ),
                interest: payment.source
            )
        }
    }

    /// Never true for only some of the payments.
    var isInterestSelected: Bool {
        let ids = interestToEnter.map(\.id)
        return !ids.isEmpty && selectedRowIDs.isSuperset(of: ids)
    }

    /// Whether every payment has a category, chosen or suggested.
    var canSelectInterest: Bool {
        interestToEnter.allSatisfy { selectedCategory(for: $0) != nil || suggestedCategory(for: $0) != nil }
    }

    /// Confirms every suggestion and ticks all the payments, or unticks them all.
    private func toggleInterest() {
        let payments = interestToEnter
        if isInterestSelected {
            selectedRowIDs.subtract(payments.map(\.id))
            return
        }
        guard canSelectInterest else { return }
        for payment in payments {
            if let suggestion = suggestedCategory(for: payment) { setCategory(suggestion, for: payment) }
        }
        selectedRowIDs.formUnion(payments.map(\.id))
    }

    /// After anything that can add a payment or take a category away.
    private func untickPartlySelectedInterest() {
        if !isInterestSelected || interestToEnter.contains(where: { selectedCategory(for: $0) == nil }) {
            selectedRowIDs.subtract(interestReading.paymentIDs)
        }
    }

    /// The category line of the interest row, or of one payment.
    func interestLine(for payments: [ActionRow]) -> EntryLine {
        var names: [String] = []
        var isSuggested = false
        for payment in payments {
            let suggestion = suggestedCategory(for: payment)
            guard let category = selectedCategory(for: payment) ?? suggestion else { return .needed("Choose a category") }
            isSuggested = isSuggested || suggestion != nil
            if !names.contains(category.name) { names.append(category.name) }
        }
        let isOneSaver = Set(payments.compactMap(\.interest?.saverID)).count == 1
        let text = isOneSaver ? names.formatted(.list(type: .and)) : "Each Saver's own category"
        return isSuggested ? .suggested(text) : .settled(text)
    }

    /// What past interest in the Saver's YNAB account was given, then what the Saver pays for,
    /// then the only category named like it. Never Ready to Assign.
    private func likelyInterestCategory(for source: InterestSource) -> YNABCategory? {
        func category(id: String) -> YNABCategory? {
            categories.lazy.flatMap(\.categories).first { $0.id == id }
        }
        if !interestOutcome.sharedAccountIDs.contains(source.ynabAccountID) {
            let usual = interestOutcome.usualCategoryIDs[source.ynabAccountID] ?? []
            if let category = usual.lazy.compactMap(category).first { return category }
            let covered = categoryHabits.categoryIDs(coveredFrom: source.ynabAccountID)
            if covered.count == 1, let category = category(id: covered[0]) { return category }
        }
        let alike = categories.flatMap(\.categories).filter { PayeeNames.alike($0.name, source.saverName) }
        return alike.count == 1 ? alike[0] : nil
    }

    /// The first day whose entries in a Saver's YNAB account can match interest of the period.
    private var interestEntriesSince: LocalDate {
        localDate(from: resultsStartDate ?? settings.startDate).adding(days: -settings.tolerance)
    }

    private func matchInterest(in reading: SaverInterestReading) -> SaverInterestOutcome {
        guard settings.saverInterest == true else { return .none }
        return SaverInterestOutcome(
            reading: reading,
            directory: saverDirectory,
            entriesSince: interestEntriesSince,
            parameters: reconciliationParameters
        )
    }

    /// For when the plan, an account or the setting changes: what was read doesn't apply any more.
    private func forgetInterest() {
        selectedRowIDs.subtract(interestReading.paymentIDs)
        interestReading = SaverInterestReading()
        interestOutcome = .none
    }

    /// The engine's rows, one per entry: a covered purchase and its cover are still two.
    private var entryGroups: [ActionGroup] {
        guard let reconciliation else { return [] }
        return [
            ActionGroup(
                id: .add,
                title: "Enter in YNAB",
                explanation: "In Up, with nothing in YNAB behind it.",
                rows: reconciliation.adds.compactMap(addRow),
                subtotalCents: reconciliation.totals.addTotalCents
            ),
            ActionGroup(
                id: .share,
                title: "Enter your half",
                explanation: "Shared costs already settled up.",
                rows: reconciliation.shareBlocks.compactMap(shareRow),
                subtotalCents: reconciliation.totals.shareTotalCents
                    + reconciliation.totals.unassignedRepaymentTotalCents
            ),
            ActionGroup(
                id: .amend,
                title: "These amounts don't match",
                explanation: "Entries to fix by hand in YNAB. Tap one to see what happened.",
                rows: reconciliation.amends.compactMap(amendRow),
                subtotalCents: reconciliation.totals.amendTotalCents
            ),
            ActionGroup(
                id: .query,
                title: "In YNAB, but not in Up",
                explanation: "YNAB entries with no counterpart in Up.",
                // An entry set to $0.00 (a fully repaid bill) moves no money, so there is nothing to check.
                rows: reconciliation.queries.filter { $0.cents != 0 }.compactMap(queryRow),
                subtotalCents: reconciliation.totals.queryTotalCents
            )
        ]
    }

    private var entryRows: [ActionRow] {
        entryGroups.flatMap(\.rows)
    }

    /// The covers shown on a purchase's row, by the purchase's Up id.
    private func covers(in rows: [ActionRow]) -> [String: CoverInfo] {
        let pairs = CoveredPurchases.pairs(
            rows: rows,
            transactions: upTransactions,
            pushedIDs: Set(pushedLog.keys)
        )
        return pairs.compactMapValues { coverID in
            guard let row = rows.first(where: { $0.id == coverID }),
                  case let .linked(accountID, accountName) = row.transfer else { return nil }
            let saverID = transaction(upID: coverID)?.transferAccountID
            return CoverInfo(
                upID: coverID,
                saverName: upAccounts.first { $0.id == saverID }?.displayName ?? accountName,
                ynabAccountID: accountID,
                ynabAccountName: accountName,
                cents: row.balanceEffectCents
            )
        }
    }

    var actionGroups: [ActionGroup] {
        let groups = entryGroups
        guard !groups.isEmpty else { return [] }
        let covers = self.covers(in: groups.flatMap(\.rows))
        let pairedCoverIDs = Set(covers.values.map(\.upID))
        // Newest first; `sorted` keeps the engine's order for rows on the same day.
        let sentRows = (groups.flatMap(\.rows) + interestPayments).filter(isLocked).sorted { $0.date > $1.date }
        let interest = ActionRow.interest(interestToEnter).map { [$0] } ?? []
        let corrections = interestCorrections
        let pendingGroups = groups.map { group in
            let engineRows = group.id == .amend ? group.rows + corrections : group.rows
            let entries = engineRows
                .filter { !isLocked($0) && !pairedCoverIDs.contains($0.id) }
                .map { row in
                    var row = row
                    if row.kind == .add { row.cover = covers[row.id] }
                    return row
                }
                .sorted { $0.date > $1.date }
            // Interest is one row at the top, whatever its dates.
            let rows = group.id == .add ? interest + entries : entries
            return ActionGroup(
                id: group.id,
                title: group.title,
                explanation: group.explanation,
                rows: rows,
                subtotalCents: rows.reduce(0) { $0 + $1.totalEffectCents }
            )
        }

        guard !sentRows.isEmpty else { return pendingGroups }
        return pendingGroups + [
            ActionGroup(
                id: .sent,
                title: "Sent",
                explanation: "Transactions already sent to YNAB.",
                rows: sentRows,
                subtotalCents: sentRows.reduce(0) { $0 + $1.balanceEffectCents }
            )
        ]
    }

    /// A covered purchase counts once, and so does all the interest together.
    var selectedSendCount: Int {
        let everyday = selectedRowIDs
            .subtracting(covers(in: entryRows).values.map(\.upID))
            .subtracting(interestReading.paymentIDs)
        return everyday.count + (isInterestSelected ? 1 : 0)
    }

    var hasRowsNeedingAction: Bool {
        actionGroups.contains { group in
            group.id != .sent && !group.rows.isEmpty
        }
    }

    var canReview: Bool {
        selectedSendCount > 0 && balanceWarning == nil
    }

    /// Nothing left to sort and the balances agree: the title, the line under the balances and the
    /// confetti all follow this one rule.
    var hasNoDiscrepancies: Bool {
        guard let reconciliation,
              reconciliation.totals.gapCents == 0,
              shownDifferenceCents == 0,
              balanceWarning == nil else { return false }
        return rowsToSortCount == 0
    }

    /// The difference as the balances card shows it.
    private var shownDifferenceCents: Int? {
        accountBalances?.differenceCents ?? reconciliation?.totals.gapCents
    }

    private var rowsToSortCount: Int {
        actionGroups.filter { $0.id != .sent }.reduce(0) { $0 + $1.rows.count }
    }

    /// The large title of the Reconcile screen: the answer the person opened the app for.
    var resultTitle: String {
        guard reconciliation != nil, let difference = shownDifferenceCents else { return "Reconcile" }
        let toSort = rowsToSortCount
        if toSort > 0 { return "\(toSort) to sort" }
        guard balanceWarning == nil else { return "Reconcile" }
        if hasNoDiscrepancies { return "Reconciled" }
        // The balances are from before the send, so what was just sent still shows as a difference.
        // Interest isn't in the everyday account, so it explains nothing here.
        let sent = entryRows.filter(isLocked).reduce(0) { $0 + $1.balanceEffectCents }
        if sent != 0, difference == sent { return "All sent" }
        return difference == 0 ? "Reconcile" : "\(Money(cents: abs(difference)).dollars) apart"
    }

    /// True when the start date differs from the automatic 1st of the month.
    var isStartDateCustom: Bool {
        !Calendar.current.isDate(settings.startDate, inSameDayAs: automaticStartDate)
    }

    /// Shown only while results from a successful refresh are on screen.
    var startDateCaption: String? {
        guard reconciliation != nil, let reconciledStartDate else { return nil }
        return "Reconciled from \(reconciledStartDate.formatted(Self.startDateFormat))"
    }

    /// What the opening screen asks for.
    var openingHint: String {
        needsSetup
            ? "Add credentials in Settings, then pull down to refresh."
            : "Pull down to see where you stand"
    }

    /// The small note at the bottom of the opening screen.
    var openingDateLine: String {
        "From \(settings.startDate.formatted(Self.startDateFormat))"
    }

    private static let startDateFormat = Date.FormatStyle.dateTime.day().month(.abbreviated).year()

    /// Records a refresh that ended without new results: the message is shown and the
    /// "Reconciled from" caption goes, because what is on screen may be out of date.
    func markRefreshFailed(_ message: String) {
        statusMessage = message
        reconciledStartDate = nil
    }

    var ynabSignInState: YNABSignInState {
        guard !ynabToken.isEmpty else { return .signedOut }
        if !hasYNABRefreshToken, let ynabTokenExpiresAt, ynabTokenExpiresAt <= Date() {
            return .expired
        }
        return .signedIn(expiresAt: ynabTokenExpiresAt)
    }

    /// True when the main screen should ask for a YNAB sign-in: this is not sample mode, and
    /// either the session has expired or the last action asked for it. First-run setup needs
    /// no check here, because `SetupView` covers the main screen until it is done.
    var showsYNABSignInPrompt: Bool {
        !isSampleMode
            && (ynabSignInState == .expired || statusMessage == Self.signInRequiredMessage)
    }

    /// True when the session renews itself, so Settings shows no expiry time.
    var hasYNABRefreshToken: Bool {
        !ynabRefreshToken.isEmpty
    }

    private var isSignedInToYNAB: Bool {
        if case .signedIn = ynabSignInState { return true }
        return false
    }

    func signInToYNAB() async {
        do {
            let tokens = try await authenticator.signIn()
            try saveYNABTokens(tokens)
            statusMessage = nil
        } catch YNABAuthError.cancelled {
            // Closing the sheet is a choice, not a failure.
        } catch {
            statusMessage = "YNAB sign-in didn't complete. Try again."
        }
    }

    /// Removes the YNAB tokens and the expiry. Plan and account IDs stay.
    func signOutOfYNAB() {
        do {
            try credentials.remove(.ynabToken)
            try credentials.remove(.ynabRefreshToken)
            ynabToken = ""
            ynabRefreshToken = ""
            setYNABTokenExpiry(nil)
        } catch {
            statusMessage = "Credentials could not be saved securely."
        }
    }

    private func setYNABTokenExpiry(_ date: Date?) {
        ynabTokenExpiresAt = date
        if let date {
            defaults.set(date, forKey: DefaultsKey.ynabTokenExpiresAt)
        } else {
            defaults.removeObject(forKey: DefaultsKey.ynabTokenExpiresAt)
        }
    }

    /// YNAB rejected the token: the session reads as expired until the next sign-in, or, with a
    /// refresh token held, the next YNAB call renews it.
    private func markYNABSessionExpired() {
        setYNABTokenExpiry(.distantPast)
    }

    /// Stores tokens from a sign-in or a renewal. YNAB may rotate the refresh token, so both are saved.
    private func saveYNABTokens(_ tokens: YNABTokens) throws {
        try credentials.save(tokens.accessToken, for: .ynabToken)
        try credentials.save(tokens.refreshToken, for: .ynabRefreshToken)
        ynabToken = tokens.accessToken
        ynabRefreshToken = tokens.refreshToken
        setYNABTokenExpiry(tokens.expiresAt)
    }

    /// A 401 from YNAB that renewing cannot fix: forget the refresh token and expire the
    /// session, so the sign-in prompt appears as it did before refresh tokens.
    private func endRenewableYNABSession() {
        try? credentials.remove(.ynabRefreshToken)
        ynabRefreshToken = ""
        markYNABSessionExpired()
    }

    /// The access token every YNAB call uses. A token with more than 60 seconds left, or with no
    /// recorded expiry (a Debug pasted token), is returned as it is; otherwise the refresh token
    /// renews it through the relay. Overlapping calls share one renewal.
    ///
    /// `rejectedToken` is a token YNAB just answered 401 to: it is renewed whatever its expiry,
    /// unless another call has already replaced it.
    private func validYNABToken(replacing rejectedToken: String? = nil) async throws(YNABTokenFailure) -> String {
        guard !ynabToken.isEmpty else { throw .signInRequired }
        if let rejectedToken {
            if ynabToken != rejectedToken, ynabRenewal == nil { return ynabToken }
        } else {
            guard let ynabTokenExpiresAt, ynabTokenExpiresAt.timeIntervalSinceNow <= 60 else {
                return ynabToken
            }
        }
        if ynabRenewal == nil {
            guard hasYNABRefreshToken else {
                // As before refresh tokens: usable until it expires, then sign in again.
                if rejectedToken == nil, let ynabTokenExpiresAt, ynabTokenExpiresAt > Date() {
                    return ynabToken
                }
                throw .signInRequired
            }
            let refreshToken = ynabRefreshToken
            let relay = tokenRelay
            ynabRenewal = Task {
                defer { ynabRenewal = nil }
                let tokens: YNABTokens
                do {
                    tokens = try await relay.refresh(refreshToken: refreshToken)
                } catch YNABRelayError.rejected {
                    endRenewableYNABSession()
                    return .failure(.signInRequired)
                } catch {
                    return .failure(.renewalUnavailable)
                }
                // If the Keychain fails, the new tokens still serve this launch from memory.
                try? credentials.save(tokens.accessToken, for: .ynabToken)
                try? credentials.save(tokens.refreshToken, for: .ynabRefreshToken)
                ynabToken = tokens.accessToken
                ynabRefreshToken = tokens.refreshToken
                setYNABTokenExpiry(tokens.expiresAt)
                return .success(tokens.accessToken)
            }
        }
        guard let renewal = ynabRenewal else { throw .signInRequired }
        return try await renewal.value.get()
    }

    // MARK: Guided setup

    /// True without an Up token, without any YNAB token, or without a YNAB plan or account.
    /// An expired YNAB session does not count: the sign-in prompt from plan 005 covers it.
    var needsSetup: Bool {
        upToken.isEmpty
            || ynabSignInState == .signedOut
            || settings.ynabPlanID.isEmpty
            || settings.ynabAccountID.isEmpty
    }

    /// The first step whose result is not saved yet.
    var setupResumeStep: SetupStep {
        if upToken.isEmpty {
            return defaults.bool(forKey: DefaultsKey.setupWelcomeDone) ? .up : .welcome
        }
        if !isSignedInToYNAB { return .ynab }
        if settings.ynabPlanID.isEmpty { return .ynabPlan }
        if settings.ynabAccountID.isEmpty { return .ynabAccount }
        if !defaults.bool(forKey: DefaultsKey.setupUpAccountChosen) { return .upAccount }
        return .done
    }

    /// Whether launch opens setup: when `needsSetup`, or when a setup that was started has
    /// not reached the Up account step, so quitting there still resumes there. People who
    /// entered IDs before guided setup existed never started it and go straight to the tabs.
    var showsSetupAtLaunch: Bool {
        needsSetup
            || (defaults.bool(forKey: DefaultsKey.setupWelcomeDone)
                && !defaults.bool(forKey: DefaultsKey.setupUpAccountChosen))
    }

    func completeSetupWelcome() {
        defaults.set(true, forKey: DefaultsKey.setupWelcomeDone)
    }

    /// Checks the token with Up and stores it in the Keychain only if Up accepts it.
    func verifyAndSaveUpToken(_ token: String) async throws(SetupError) {
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw SetupError(message: Self.upTokenRejectedMessage, isRetryable: false)
        }
        do {
            try await makeUpClient(trimmed).ping()
        } catch NetworkError.invalidToken {
            throw SetupError(message: Self.upTokenRejectedMessage, isRetryable: false)
        } catch {
            throw Self.setupError(for: error)
        }
        do {
            try credentials.save(trimmed, for: .upToken)
        } catch {
            throw SetupError(message: "Credentials could not be saved securely.", isRetryable: true)
        }
        upToken = trimmed
    }

    static let upTokenRejectedMessage = "Up didn't accept that token."

    /// The rows for a list. Plans are most recently modified first; the Up list starts
    /// with "All accounts".
    func pickerOptions(for kind: AccountPickerKind) async throws(SetupError) -> [PickerOption] {
        switch kind {
        case .ynabPlan:
            let plans = try await ynabRequest { try await $0.fetchPlans() }
            return plans
                .sorted { ($0.lastModifiedOn ?? .distantPast) > ($1.lastModifiedOn ?? .distantPast) }
                .map { PickerOption(id: $0.id, name: $0.name, balanceCents: nil) }
        case .ynabAccount:
            let planID = settings.ynabPlanID
            guard !planID.isEmpty else {
                throw SetupError(message: "Choose a YNAB plan first.", isRetryable: false)
            }
            let accounts = try await ynabRequest { try await $0.fetchAccounts(planID: planID) }
            return accounts.map { PickerOption(id: $0.id, name: $0.name, balanceCents: $0.balanceCents) }
        case .upAccount:
            guard !upToken.isEmpty else {
                throw SetupError(message: "Add your Up API token in Settings before refreshing.", isRetryable: false)
            }
            let accounts: [UpAccountSummary]
            do {
                accounts = try await makeUpClient(upToken).fetchAccounts()
            } catch {
                throw Self.setupError(for: error)
            }
            return [PickerOption(id: PickerOption.allUpAccountsID, name: "All accounts", balanceCents: nil)]
                + accounts.map {
                    PickerOption(
                        id: $0.id,
                        name: $0.displayName,
                        balanceCents: $0.balanceCents,
                        upAccountType: $0.accountType
                    )
                }
        }
    }

    /// The saved choice if it is still in the list; otherwise the only sensible choice, if any.
    func preselectedOptionID(for kind: AccountPickerKind, in options: [PickerOption]) -> String? {
        if let current = selectedOptionID(for: kind), options.contains(where: { $0.id == current }) {
            return current
        }
        return Self.singleOptionID(for: kind, in: options)
    }

    /// The YNAB plan when there is exactly one, or the Up account when exactly one is
    /// `TRANSACTIONAL`. YNAB accounts are never preselected.
    static func singleOptionID(for kind: AccountPickerKind, in options: [PickerOption]) -> String? {
        switch kind {
        case .ynabPlan:
            return options.count == 1 ? options[0].id : nil
        case .ynabAccount:
            return nil
        case .upAccount:
            let transactional = options.filter { $0.upAccountType == "TRANSACTIONAL" }
            return transactional.count == 1 ? transactional[0].id : nil
        }
    }

    /// The ID saved for a list, or nil when nothing has been chosen. The Up list's
    /// "All accounts" counts as chosen once setup or Settings has picked it.
    func selectedOptionID(for kind: AccountPickerKind) -> String? {
        switch kind {
        case .ynabPlan:
            return settings.ynabPlanID.isEmpty ? nil : settings.ynabPlanID
        case .ynabAccount:
            return settings.ynabAccountID.isEmpty ? nil : settings.ynabAccountID
        case .upAccount:
            if !settings.upAccountID.isEmpty { return settings.upAccountID }
            return defaults.bool(forKey: DefaultsKey.setupUpAccountChosen) ? PickerOption.allUpAccountsID : nil
        }
    }

    /// Saves a choice and its display name straight away. A different plan clears the
    /// YNAB account, which belongs to the old plan.
    func select(_ option: PickerOption, for kind: AccountPickerKind) {
        if option.id != selectedOptionID(for: kind) { forgetInterest() }
        switch kind {
        case .ynabPlan:
            if option.id != settings.ynabPlanID {
                settings.ynabAccountID = ""
                accountSettings.ynabAccountID = nil
                setName(nil, key: DefaultsKey.ynabAccountName)
                switchSaverLinks(toPlan: option.id)
            }
            settings.ynabPlanID = option.id
            accountSettings.ynabPlanID = option.id
            setName(option.name, key: DefaultsKey.ynabPlanName)
        case .ynabAccount:
            settings.ynabAccountID = option.id
            accountSettings.ynabAccountID = option.id
            setName(option.name, key: DefaultsKey.ynabAccountName)
        case .upAccount:
            let isAll = option.id == PickerOption.allUpAccountsID
            settings.upAccountID = option.id
            accountSettings.upAccountID = isAll ? nil : option.id
            setName(isAll ? nil : option.name, key: DefaultsKey.upAccountName)
            defaults.set(true, forKey: DefaultsKey.setupUpAccountChosen)
        }
        forgetUnresolvedSendOfAnotherAccount()
    }

    /// Saver links, the YNAB account list and the categories' amounts belong to one plan.
    private func switchSaverLinks(toPlan planID: String) {
        ynabAccounts = []
        categoryBalances = [:]
        saverLinks = SaverLinksStore(defaults: defaults).load(planID: planID)
    }

    /// What Settings shows for a list: the saved name, "Selected" for an ID with no
    /// name, and never the raw ID.
    func selectionDisplayName(for kind: AccountPickerKind) -> String {
        switch kind {
        case .ynabPlan:
            guard !settings.ynabPlanID.isEmpty else { return "Not selected" }
            return ynabPlanName ?? "Selected"
        case .ynabAccount:
            guard !settings.ynabAccountID.isEmpty else { return "Not selected" }
            return ynabAccountName ?? "Selected"
        case .upAccount:
            guard !settings.upAccountID.isEmpty else { return "All accounts" }
            return upAccountName ?? "Selected"
        }
    }

    /// The line under "Accounts" in Settings: what is compared, or what YNAB needs.
    var accountsSummary: (text: String, needsAttention: Bool) {
        switch ynabSignInState {
        case .expired:
            ("Your YNAB session has expired", true)
        case .signedOut:
            ("Sign in with YNAB", true)
        case .signedIn:
            (
                "\(selectionDisplayName(for: .upAccount)) · \(selectionDisplayName(for: .ynabAccount))",
                false
            )
        }
    }

    private func setName(_ name: String?, key: String) {
        switch key {
        case DefaultsKey.ynabPlanName: ynabPlanName = name
        case DefaultsKey.ynabAccountName: ynabAccountName = name
        default: upAccountName = name
        }
        if let name {
            defaults.set(name, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    /// Runs a YNAB list request. A rejected token is renewed once when a refresh token is
    /// held; otherwise it expires the session, as in refresh.
    private func ynabRequest<T>(
        _ operation: (any YNABClientProtocol) async throws -> T
    ) async throws(SetupError) -> T {
        guard isSignedInToYNAB else {
            throw SetupError(message: Self.signInRequiredMessage, isRetryable: false)
        }
        var token = try await setupToken()
        var mayRenew = true
        while true {
            do {
                return try await operation(makeYNABClient(token))
            } catch NetworkError.invalidToken where mayRenew && hasYNABRefreshToken {
                mayRenew = false
                token = try await setupToken(replacing: token)
            } catch NetworkError.invalidToken {
                if hasYNABRefreshToken {
                    endRenewableYNABSession()
                } else {
                    markYNABSessionExpired()
                }
                throw SetupError(message: Self.signInRequiredMessage, isRetryable: false)
            } catch {
                throw Self.setupError(for: error)
            }
        }
    }

    /// `validYNABToken` with its failure worded for setup and the Settings pickers.
    private func setupToken(replacing rejectedToken: String? = nil) async throws(SetupError) -> String {
        do {
            return try await validYNABToken(replacing: rejectedToken)
        } catch {
            throw SetupError(message: error.message, isRetryable: error == .renewalUnavailable)
        }
    }

    /// The refresh messages for each `NetworkError`, reused by setup.
    private static func setupError(for error: Error) -> SetupError {
        let message: String
        switch error as? NetworkError {
        case .timedOut:
            message = "A request timed out after 30 seconds. Check your connection and try again."
        case .paginationLoop:
            message = "Up returned a repeated pagination link. Refresh stopped to prevent an infinite loop."
        case .invalidToken:
            message = "An API token is invalid or has been revoked. Check Settings."
        case .wrongPlanOrAccount:
            message = "The YNAB plan or account could not be found. Check Settings."
        case .rateLimited:
            message = "The service is rate limited. Try refreshing later."
        default:
            message = "Something went wrong. Try again in a moment."
        }
        return SetupError(message: message, isRetryable: true)
    }

    func useAutomaticStartDate() {
        let monthStart = ReconcileSettings.defaults().startDate
        automaticStartDate = monthStart
        settings.startDate = monthStart
    }

    func refresh() async {
        // Roll the window forward across a month boundary, but keep a manual choice.
        if !isStartDateCustom {
            useAutomaticStartDate()
        }
        guard isSignedInToYNAB else {
            markRefreshFailed(Self.signInRequiredMessage)
            return
        }
        if let fixtureRefresh {
            // Fixture models hold a token with no expiry, so this only renews under
            // `-FakeExpiredYNABSession`, against its fake relay.
            do {
                _ = try await validYNABToken()
            } catch {
                markRefreshFailed(error.message)
                return
            }
            fixtureRefresh()
            return
        }
        guard !upToken.isEmpty else {
            markRefreshFailed("Add your Up API token in Settings before refreshing.")
            return
        }
        guard !settings.ynabPlanID.isEmpty, !settings.ynabAccountID.isEmpty else {
            markRefreshFailed("Choose a YNAB plan and account in Settings before refreshing.")
            return
        }
        isRefreshing = true
        statusMessage = nil
        refreshProgress = .connecting
        let operationID = UUID()
        refreshID = operationID
        defer {
            if refreshID == operationID {
                refreshTask = nil
                refreshID = nil
                refreshProgress = nil
                isRefreshing = false
            }
        }

        var ynabToken: String
        do {
            ynabToken = try await validYNABToken()
        } catch {
            markRefreshFailed(error.message)
            return
        }
        // Cancel during a renewal has no task to stop yet; honour it here.
        guard refreshID == operationID, refreshProgress != .cancelling else {
            statusMessage = nil
            return
        }

        let upToken = self.upToken
        let planID = settings.ynabPlanID
        let accountID = settings.ynabAccountID
        let upAccountID = settings.upAccountID.isEmpty ? nil : settings.upAccountID
        let startDate = settings.startDate
        let since = localDate(from: startDate)
        // A year of entries covers yearly bills; an earlier start date needs no more than itself.
        let yearAgo = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? startDate
        let historySince = min(since, localDate(from: yearAgo))
        let timeZone = TimeZone.current
        let parameters = reconciliationParameters
        let saverLinks = self.saverLinks
        let month = LocalDate.today
        let readsInterest = settings.saverInterest == true
        let transport = self.transport
        let progress: @Sendable (RefreshProgress) async -> Void = { [weak self] value in
            await self?.setRefreshProgress(value, operationID: operationID)
        }
        // A 401 with a refresh token held renews the token and runs the refresh once more.
        var mayRenew = true
        while true {
            let task = Task.detached(priority: .userInitiated) { [ynabToken] in
                try await Self.performRefresh(
                    upToken: upToken,
                    ynabToken: ynabToken,
                    planID: planID,
                    accountID: accountID,
                    upAccountID: upAccountID,
                    since: since,
                    historySince: historySince,
                    month: month,
                    timeZone: timeZone,
                    parameters: parameters,
                    saverLinks: saverLinks,
                    readsInterest: readsInterest,
                    transport: transport,
                    progress: progress
                )
            }
            refreshTask = task
            do {
                let output = try await task.value
                guard refreshID == operationID else { return }
                // Something sent earlier may have arrived. Logged before the results are shown.
                var entries = output.interest?.entries ?? [:]
                entries[accountID] = output.ynab
                let isLogSaved = logArrivals(in: entries, planID: planID, accountID: accountID) != nil
                upTransactions = output.up
                ynabTransactions = output.ynab
                categories = output.categories.groups
                readyToAssign = output.categories.readyToAssign
                categoryBalances = output.categoryBalances
                payees = output.payees
                upAccounts = output.upAccounts
                ynabAccounts = output.ynabAccounts
                accountBalances = output.accountBalances
                interestReading = output.interest ?? SaverInterestReading()
                resultsStartDate = startDate
                learnCategories(from: output.history)
                if parameters.sentIDs == reconciliationParameters.sentIDs {
                    installReconciliation(output.reconciliation)
                } else {
                    // The log changed after the refresh started.
                    reconcile()
                }
                lastRefreshDate = Date()
                reconciledStartDate = startDate
                defaults.set(lastRefreshDate, forKey: DefaultsKey.lastRefresh)
                statusMessage = if !isLogSaved {
                    Self.logNotSavedMessage
                } else if output.interest == nil {
                    Self.interestNotCheckedMessage
                } else {
                    nil
                }
            } catch is CancellationError {
                statusMessage = nil
            } catch RefreshFailure.ynabUnauthorized where mayRenew && hasYNABRefreshToken {
                mayRenew = false
                do {
                    ynabToken = try await validYNABToken(replacing: ynabToken)
                } catch {
                    markRefreshFailed(error.message)
                    return
                }
                guard refreshID == operationID, refreshProgress != .cancelling else {
                    statusMessage = nil
                    return
                }
                continue
            } catch RefreshFailure.overallTimeout {
                markRefreshFailed("Refresh stopped after 3 minutes. Try a more recent start date or try again.")
            } catch NetworkError.timedOut {
                markRefreshFailed("A request timed out after 30 seconds. Check your connection and try again.")
            } catch RefreshFailure.ynabUnauthorized {
                if hasYNABRefreshToken {
                    endRenewableYNABSession()
                } else {
                    markYNABSessionExpired()
                }
                markRefreshFailed(Self.signInRequiredMessage)
            } catch NetworkError.paginationLoop {
                markRefreshFailed("Up returned a repeated pagination link. Refresh stopped to prevent an infinite loop.")
            } catch NetworkError.invalidToken {
                markRefreshFailed("An API token is invalid or has been revoked. Check Settings.")
            } catch NetworkError.wrongPlanOrAccount {
                markRefreshFailed("The YNAB plan or account could not be found. Check Settings.")
            } catch NetworkError.rateLimited {
                markRefreshFailed("The service is rate limited. Try refreshing later.")
            } catch {
                markRefreshFailed("Refresh failed. Try again in a moment.")
            }
            return
        }
    }

    func cancelRefresh() {
        guard isRefreshing else { return }
        refreshProgress = .cancelling
        refreshTask?.cancel()
    }

    @discardableResult
    func saveSettings() -> Bool {
        do {
            if upToken.isEmpty {
                try credentials.remove(.upToken)
            } else {
                try credentials.save(upToken, for: .upToken)
            }
            // A token typed into the Debug-only field replaces the OAuth one and has no expiry.
            let storedYNABToken = try credentials.value(for: .ynabToken) ?? ""
            if ynabToken != storedYNABToken {
                setYNABTokenExpiry(nil)
            }
            if ynabToken.isEmpty {
                try credentials.remove(.ynabToken)
            } else {
                try credentials.save(ynabToken, for: .ynabToken)
            }
            if settings.saverInterest != true
                || settings.ynabPlanID != (accountSettings.ynabPlanID ?? "")
                || settings.ynabAccountID != (accountSettings.ynabAccountID ?? "")
                || settings.upAccountID != (accountSettings.upAccountID ?? "") {
                forgetInterest()
            }
            // A raw ID typed in the Debug fields no longer matches its saved name.
            if settings.ynabPlanID != (accountSettings.ynabPlanID ?? "") {
                setName(nil, key: DefaultsKey.ynabPlanName)
                switchSaverLinks(toPlan: settings.ynabPlanID)
            }
            if settings.ynabAccountID != (accountSettings.ynabAccountID ?? "") {
                setName(nil, key: DefaultsKey.ynabAccountName)
            }
            if settings.upAccountID != (accountSettings.upAccountID ?? "") {
                setName(nil, key: DefaultsKey.upAccountName)
            }
            forgetUnresolvedSendOfAnotherAccount()
            accountSettings.ynabPlanID = settings.ynabPlanID.nilIfEmpty
            accountSettings.ynabAccountID = settings.ynabAccountID.nilIfEmpty
            accountSettings.upAccountID = settings.upAccountID.nilIfEmpty
            // Changing the setting by hand answers the question for this account.
            if settings.sharedAccount != defaults.bool(forKey: DefaultsKey.sharedAccount) {
                rememberSharedAccountAnswer()
            }
            persistParameters()
            statusMessage = nil
            if !upTransactions.isEmpty || !ynabTransactions.isEmpty {
                reconcile()
            }
            return true
        } catch {
            statusMessage = "Credentials could not be saved securely."
            return false
        }
    }

    func selectCandidate(depositID: String, purchaseID: String) {
        splitDecisions[depositID] = .purchase(id: purchaseID)
        reconcile()
    }

    func rejectSplit(depositID: String) {
        splitDecisions[depositID] = .notASplit
        reconcile()
    }

    func resetSplitToAutomatic(depositID: String) {
        splitDecisions[depositID] = nil
        reconcile()
    }

    func hasManualSplitSelection(depositID: String) -> Bool {
        guard case .purchase = splitDecisions[depositID] else { return false }
        return true
    }

    func splitBlock(depositID: String) -> ShareBlock? {
        reconciliation?.shareBlocks.first { $0.depositID == depositID }
    }

    func transaction(upID: String) -> UpTransaction? {
        upTransactions.first { $0.id == upID }
    }

    func draft(for row: ActionRow) -> TransactionDraft {
        if let draft = drafts[row.id] { return draft }
        return TransactionDraft(
            payee: row.interest == nil ? row.title : "Interest",
            categoryID: nil,
            categoryName: nil
        )
    }

    func setPayee(_ payee: String, for rowID: String) {
        var draft = drafts[rowID] ?? TransactionDraft(payee: payee, categoryID: nil, categoryName: nil)
        draft.payee = payee
        drafts[rowID] = draft
    }

    /// Income goes to Ready to Assign; spending and transfers never do.
    func offersReadyToAssign(for row: ActionRow) -> Bool {
        readyToAssign != nil
            && row.kind == .add
            && row.balanceEffectCents > 0
            && row.transfer == nil
    }

    private func learnCategories(from history: [YNABTransaction]) {
        let selectable = categories.flatMap(\.categories) + [readyToAssign].compactMap { $0 }
        categoryHabits = CategoryHabits(transactions: history, selectableIDs: Set(selectable.map(\.id)))
    }

    /// The category last used for this row's payee, or the one its Saver usually pays for, while
    /// the row has none. It is only shown: the person confirms it with the row's radio button, or
    /// chooses another.
    func suggestedCategory(for row: ActionRow) -> YNABCategory? {
        guard row.isSendable, row.transfer == nil, !isLocked(row) else { return nil }
        // A payment of interest whose category is gone from YNAB needs one again.
        let hasCategory = row.interest == nil
            ? draft(for: row).categoryID != nil
            : selectedCategory(for: row) != nil
        guard !hasCategory else { return nil }
        return likelyCategories(for: row).first
    }

    /// Up to three categories for the top of the picker: those used for this payee or with the
    /// Saver that covered it or, when there are none, the ones used most. Ready to Assign has its
    /// own section there.
    func suggestedCategories(for row: ActionRow) -> [YNABCategory] {
        var suggestions = likelyCategories(for: row)
        if suggestions.isEmpty, row.balanceEffectCents < 0 {
            suggestions = categoryHabits.mostUsedCategoryIDs.compactMap { selectableCategory(id: $0, for: row) }
        }
        return Array(suggestions.filter { $0.id != readyToAssign?.id }.prefix(3))
    }

    /// The payee's categories, then the Saver's. A Saver that pays for one thing says more than the
    /// payee, so its only category goes first.
    private func likelyCategories(for row: ActionRow) -> [YNABCategory] {
        if let source = row.interest { return [likelyInterestCategory(for: source)].compactMap { $0 } }
        let usual = usualCategories(for: row)
        let covered = saverCategories(for: row)
        var seen: Set<String> = []
        return (covered.count == 1 ? covered + usual : usual + covered).filter { seen.insert($0.id).inserted }
    }

    /// For a purchase covered from a Saver, the categories of what that Saver covered before, the
    /// latest first. With none, the only category named like the Saver.
    private func saverCategories(for row: ActionRow) -> [YNABCategory] {
        guard let cover = row.cover else { return [] }
        let learned = categoryHabits.categoryIDs(coveredFrom: cover.ynabAccountID)
            .compactMap { selectableCategory(id: $0, for: row) }
        guard learned.isEmpty else { return learned }
        let alike = categories.flatMap(\.categories).filter { PayeeNames.alike($0.name, cover.saverName) }
        return alike.count == 1 ? alike : []
    }

    private func usualCategories(for row: ActionRow) -> [YNABCategory] {
        categoryHabits.categoryIDs(forPayee: draft(for: row).payee)
            .compactMap { selectableCategory(id: $0, for: row) }
    }

    /// Nil for Ready to Assign on a row that isn't money in.
    private func selectableCategory(id: String, for row: ActionRow) -> YNABCategory? {
        if let readyToAssign, readyToAssign.id == id {
            return offersReadyToAssign(for: row) ? readyToAssign : nil
        }
        return categories.lazy.flatMap(\.categories).first { $0.id == id }
    }

    func setCategory(_ category: YNABCategory?, for row: ActionRow) {
        // A transfer has no category.
        guard row.transfer == nil else { return }
        if let category, category.id == readyToAssign?.id, !offersReadyToAssign(for: row) { return }
        var draft = draft(for: row)
        let wasCategoryRequired = draft.categoryID == nil
        draft.categoryID = category?.id
        draft.categoryName = category?.name
        drafts[row.id] = draft

        // Interest is ticked as a whole, on the main screen, and never by choosing a category.
        guard row.interest == nil else {
            untickPartlySelectedInterest()
            return
        }

        if category == nil {
            selectedRowIDs.subtract(entryIDs(for: row))
        } else if wasCategoryRequired,
                  balanceWarning == nil,
                  !pushedLogNeedsReset,
                  row.isSendable,
                  !isLocked(row) {
            selectedRowIDs.formUnion(entryIDs(for: row))
        }
    }

    /// Looked up again, because a row on screen can be older than the last reconciliation.
    private func entryIDs(for row: ActionRow) -> Set<String> {
        var row = row
        row.cover = row.kind == .add ? covers(in: entryRows)[row.id] : nil
        return row.entryIDs
    }

    func selectedCategory(for row: ActionRow) -> YNABCategory? {
        guard let id = drafts[row.id]?.categoryID else { return nil }
        if let readyToAssign, readyToAssign.id == id { return readyToAssign }
        return categories.lazy.flatMap(\.categories).first { $0.id == id }
    }

    /// True when the row's Up transactions were already sent, so sending it again would duplicate
    /// them. Corrections and queries are never sent: a correction carries the id of its purchase,
    /// which is in the log when the app entered it, but the fix in YNAB is still to be made.
    func isLocked(_ row: ActionRow) -> Bool {
        switch row.kind {
        case .add, .share:
            sourceIDs(for: row).contains { pushedLog[$0] != nil }
        case .amend, .query:
            false
        }
    }

    /// True when the row has everything YNAB needs: a category, or a linked Saver.
    func isReadyToSend(_ row: ActionRow) -> Bool {
        guard row.isSendable, !isLocked(row) else { return false }
        if case .linked = row.transfer { return true }
        return draft(for: row).categoryID != nil
    }

    /// Ticks or unticks a row. On a row with a suggested category, this confirms the suggestion.
    func toggleSelection(for row: ActionRow) {
        guard balanceWarning == nil, !pushedLogNeedsReset else { return }
        guard row.payments.isEmpty else {
            toggleInterest()
            return
        }
        if let suggestion = suggestedCategory(for: row) {
            setCategory(suggestion, for: row)
            return
        }
        guard isReadyToSend(row) else { return }
        if selectedRowIDs.contains(row.id) {
            selectedRowIDs.subtract(entryIDs(for: row))
        } else {
            selectedRowIDs.formUnion(entryIDs(for: row))
        }
    }

    func prepareReview() {
        dismissSendResult()
        guard let reconciliation else { return }
        if statusMessage == Self.saverSideNotClearedMessage { statusMessage = nil }
        guard balanceWarning == nil else {
            statusMessage = "Sending is blocked until the reconciliation balance identity is restored."
            return
        }
        guard !pushedLogNeedsReset else {
            statusMessage = "Clear the unreadable pushed log in Settings, under Advanced, before sending."
            return
        }
        guard !settings.ynabPlanID.isEmpty, !settings.ynabAccountID.isEmpty else {
            statusMessage = "Add YNAB plan and account IDs in Settings before reviewing."
            return
        }
        // The everyday entries first, then the interest: `preparedSend` keeps that order.
        let selections = (sendableRows.filter { selectedRowIDs.contains($0.id) }
            + (isInterestSelected ? interestToEnter : []))
            .map {
                let draft = draft(for: $0)
                return SendSelection(rowID: $0.id, categoryID: draft.categoryID, payee: draft.payee)
            }
        let prepared = preparedSend(
            for: selections,
            reconciliation: reconciliation,
            interest: interestOutcome,
            accountID: settings.ynabAccountID
        )
        guard prepared.rejections.isEmpty,
              prepared.skippedLoggedRowIDs.isEmpty,
              !prepared.request.transactions.isEmpty else {
            statusMessage = "The selected rows are no longer ready to send. Review their payees and categories."
            selectedRowIDs.subtract(prepared.skippedLoggedRowIDs)
            return
        }
        guard let review = makeReview(
            id: UUID(),
            prepared: prepared,
            selections: selections,
            planID: settings.ynabPlanID,
            accountID: settings.ynabAccountID
        ) else {
            statusMessage = "The YNAB payload could not be encoded."
            return
        }
        self.review = review
        sendResultMessage = nil
    }

    /// The everyday entries, then the interest. `selections` are in that order already.
    private func preparedSend(
        for selections: [SendSelection],
        reconciliation: Reconciliation,
        interest: SaverInterestOutcome,
        accountID: String
    ) -> PreparedSend {
        let interestIDs = interestReading.paymentIDs
        let directory = saverDirectory
        let unlinkedSavers = Set(directory.unlinkedSavers.map(\.id))
        let unlinkedSaverUpIDs = upTransactions
            .filter { $0.transferAccountID.map(unlinkedSavers.contains) ?? false }
            .map(\.id)
        let pushedIDs = Set(pushedLog.keys)
        let everyday = YNABPayloadBuilder().build(
            reconciliation: reconciliation,
            upTransactions: upTransactions,
            selections: selections.filter { !interestIDs.contains($0.rowID) },
            accountID: accountID,
            heldStatus: settings.heldStatus,
            pushedIDs: pushedIDs,
            transferPayeeIDs: directory.transferPayeeIDs,
            unlinkedSaverUpIDs: Set(unlinkedSaverUpIDs)
        )
        let payments = YNABPayloadBuilder().buildInterest(
            missing: interest.missing.compactMap { interest.payments[$0] }.map {
                InterestToEnter(transaction: $0.transaction, accountID: $0.source.ynabAccountID)
            },
            selections: selections.filter { interestIDs.contains($0.rowID) },
            pushedIDs: pushedIDs
        )
        return PreparedSend(
            request: YNABCreateRequest(
                transactions: everyday.request.transactions + payments.request.transactions
            ),
            sourceIDs: everyday.sourceIDs + payments.sourceIDs,
            rejections: everyday.rejections + payments.rejections,
            skippedLoggedRowIDs: everyday.skippedLoggedRowIDs + payments.skippedLoggedRowIDs
        )
    }

    /// Nil only when the request can't be encoded.
    private func makeReview(
        id: UUID,
        prepared: PreparedSend,
        selections: [SendSelection],
        planID: String,
        accountID: String,
        removed: [RemovedRow] = [],
        mayHaveBeenSent: Bool = false
    ) -> SendReview? {
        guard let payloadData = try? prepared.request.encoded(),
              let payloadJSON = String(data: payloadData, encoding: .utf8) else { return nil }
        let entries = zip(prepared.request.transactions, prepared.sourceIDs).map { transaction, ids in
            // Only interest is made in another account than the everyday one.
            let source = transaction.accountID == accountID
                ? nil
                : ids.first.flatMap { interestOutcome.payments[$0]?.source }
            return ReviewRow(
                id: ids.joined(separator: ":"),
                date: transaction.date,
                payee: source?.title ?? reviewTitle(for: transaction),
                category: transaction.categoryID.map(categoryName) ?? "Transfer, no category",
                cents: transaction.amount / 10,
                saverAccount: transferAccount(for: transaction).map {
                    ReviewAccount(id: $0.id, name: $0.name)
                },
                madeIn: source.map { ReviewAccount(id: $0.ynabAccountID, name: $0.ynabAccountName) }
            )
        }
        let entryIDs = Set(entries.map(\.id))
        let covers = self.covers(in: entryRows).filter {
            entryIDs.contains($0.key) && entryIDs.contains($0.value.upID)
        }
        let pairedCoverIDs = Set(covers.values.map(\.upID))
        let rows = entries.filter { !pairedCoverIDs.contains($0.id) }.map { entry in
            var row = entry
            row.coveredFrom = covers[entry.id]?.saverName
            row.coverID = covers[entry.id]?.upID
            return row
        }
        return SendReview(
            id: id,
            rows: rows,
            payloadJSON: payloadJSON,
            prepared: prepared,
            planID: planID,
            accountID: accountID,
            entries: entries,
            accountName: ynabAccounts.first { $0.id == accountID }?.name ?? ynabAccountName,
            selections: selections,
            removed: removed,
            mayHaveBeenSent: mayHaveBeenSent
        )
    }

    private func transferAccount(for transaction: YNABCreateTransaction) -> YNABAccountSummary? {
        guard let payeeID = transaction.payeeID else { return nil }
        return ynabAccounts.first { $0.transferPayeeID == payeeID }
    }

    private func reviewTitle(for transaction: YNABCreateTransaction) -> String {
        guard transaction.payeeID != nil else { return transaction.payeeName ?? "No payee" }
        let account = transferAccount(for: transaction)?.name ?? "Saver"
        return transaction.amount < 0 ? "Transfer to \(account)" : "Transfer from \(account)"
    }

    /// Whether the review says that the Saver side will stay uncleared: only once the person has
    /// chosen that.
    func leavesSaverSideUncleared(_ review: SendReview) -> Bool {
        settings.clearSaverSide == false && review.hasClearedTransfer
    }

    /// Keeps the answer for good. The send goes on with either.
    func answerSaverSideQuestion(clear: Bool) {
        settings.clearSaverSide = clear
        persistSaverSideAnswer()
        isAskingAboutSaverSide = false
    }

    /// Sends the review. The first time it holds a transfer sent as cleared, it only asks about
    /// the Saver side; the answer calls this again.
    func confirmSend() async {
        guard let review, sendResult == nil, !isSending, !review.rows.isEmpty else { return }
        // Sample mode is always a dry run, whatever the toggle says.
        if settings.dryRun || isSampleMode {
            sendResultMessage = "Dry run complete. Nothing was sent or added to the pushed log."
            return
        }
        guard isSignedInToYNAB else {
            statusMessage = Self.signInRequiredMessage
            sendResultMessage = Self.signInRequiredMessage
            return
        }
        if settings.clearSaverSide == nil, review.hasClearedTransfer {
            isAskingAboutSaverSide = true
            return
        }
        sendResultMessage = nil
        isSending = true
        isCheckingYNAB = true
        defer {
            isSending = false
            isCheckingYNAB = false
        }
        let ynabToken: String
        do {
            ynabToken = try await validYNABToken()
        } catch {
            statusMessage = error.message
            sendResultMessage = error.message
            return
        }
        do {
            guard try await confirmOwner() else {
                sendResultMessage = "Authentication failed. Nothing was sent."
                return
            }
        } catch let error as LAError where error.code == .userCancel || error.code == .systemCancel || error.code == .appCancel {
            sendResultMessage = "Authentication was cancelled. Nothing was sent."
            return
        } catch {
            sendResultMessage = "Authentication failed. Nothing was sent."
            return
        }

        let client = YNABClient(token: ynabToken, httpClient: RetryingHTTPClient(transport: transport))
        // Someone else may have entered these since the last refresh, or an earlier send may have
        // arrived late.
        let interestAccountIDs = self.interestAccountIDs(for: review)
        let ynabIDsBefore: Set<String>
        let late: UnresolvedSend.Arrivals
        let month = LocalDate.today
        let balancesBefore: [String: YNABCategoryBalance]
        do {
            let planID = review.planID
            let transport = self.transport
            let usesCategories = !usedCategories(in: review).isEmpty
            async let balances = usesCategories
                ? await Self.readCategoryBalances(planID: planID, month: month, token: ynabToken, transport: transport)
                : nil
            let latest = try await readEntries(for: review, interestAccountIDs: interestAccountIDs, with: client)
            balancesBefore = await balances ?? categoryBalances
            guard let arrivals = logArrivals(
                in: latest,
                planID: review.planID,
                accountID: review.accountID
            ) else { return }
            guard isStillCurrent(review, against: latest) else {
                await clearSaverSides(arrivals.saverSideIDs, planID: review.planID, with: client)
                return
            }
            // Cleared after the create, so nothing slow comes between the check and the create.
            late = arrivals
            ynabIDsBefore = Set(latest.values.joined().map(\.id))
        } catch {
            sendResultMessage = sendFailureMessage(
                for: error,
                // An earlier attempt may have reached YNAB; a failed check can't rule that out.
                otherwise: review.mayHaveBeenSent ? Self.maybeSentMessage : Self.checkFailedMessage
            )
            return
        }
        isCheckingYNAB = false

        let isClearSuccess: Bool
        var saverSideIDs: [String?] = []
        do {
            let created = try await client.createTransactions(
                planID: review.planID,
                request: review.prepared.request
            )
            isClearSuccess = created.ids.count == review.prepared.request.transactions.count
            saverSideIDs = Self.saverSideIDs(of: created, for: review)
        } catch where Self.wasRefused(error) {
            // Without a connection YNAB refused nothing, so an earlier send stays in doubt.
            if !(error is URLError) { unresolvedSend = nil }
            sendResultMessage = sendFailureMessage(for: error, otherwise: Self.nothingSentMessage)
            await clearSaverSides(late.saverSideIDs, planID: review.planID, with: client)
            return
        } catch {
            isClearSuccess = false
        }

        // The create is never repeated here. Reading YNAB again shows what it did.
        isCheckingYNAB = true
        if isClearSuccess {
            unresolvedSend = nil
            // Logged before reading, so nothing that happens next can lose it.
            guard logAsSent(review.prepared.sourceIDs.flatMap { $0 }) else { return }
            await clearSaverSides(late.saverSideIDs + saverSideIDs, planID: review.planID, with: client)
            var reading = await readYNABAgain(for: review, interestAccountIDs: interestAccountIDs, with: client)
            if let first = reading, arrivedCount(of: review, in: first) < review.selections.count {
                await pause(.seconds(3))
                reading = await readYNABAgain(for: review, interestAccountIDs: interestAccountIDs, with: client) ?? first
            }
            let result = await readSendResult(of: review, since: balancesBefore, month: month, token: ynabToken)
            closeReview(installing: reading, showing: result)
        } else {
            self.review?.mayHaveBeenSent = true
            keepUnresolved(review, ynabIDsBefore: ynabIDsBefore)
            await clearSaverSides(late.saverSideIDs, planID: review.planID, with: client)
            guard let reading = await resolveUnclearSend(
                of: review,
                interestAccountIDs: interestAccountIDs,
                with: client
            ) else { return }
            let result = await readSendResult(of: review, since: balancesBefore, month: month, token: ynabToken)
            closeReview(installing: reading, showing: result)
        }
    }

    /// The other side of each transfer in the review that was sent as cleared, from YNAB's answer
    /// to the create. Nil for one it doesn't name.
    private static func saverSideIDs(of created: YNABCreateResult, for review: SendReview) -> [String?] {
        let expected = review.prepared.request.transactions.count(where: \.isClearedTransfer)
        let named = created.transfers
            .filter { $0.accountID == review.accountID && $0.cleared == "cleared" }
            .map(\.otherSideID)
            .prefix(expected)
        return Array(named) + Array(repeating: nil, count: expected - named.count)
    }

    /// Marks the Saver side of transfers this app has just sent as cleared, if the person agreed.
    /// The transfers are in YNAB and logged by now, so a failure only leaves a message for the
    /// main screen.
    private func clearSaverSides(_ ids: [String?], planID: String, with client: YNABClient) async {
        guard settings.clearSaverSide == true, !ids.isEmpty else { return }
        let known = ids.compactMap { $0 }
        do {
            try await client.markCleared(planID: planID, transactionIDs: known)
            if known.count == ids.count { return }
        } catch {
            // Said below, like a side YNAB didn't name.
        }
        statusMessage = Self.saverSideNotClearedMessage
    }

    /// Finds out what an unclear answer to the create meant. Returns what YNAB holds when
    /// everything arrived; otherwise the review stays open and says what is known.
    private func resolveUnclearSend(
        of review: SendReview,
        interestAccountIDs: Set<String>,
        with client: YNABClient
    ) async -> YNABReading? {
        for attempt in 1...2 {
            if attempt > 1 { await pause(.seconds(3)) }
            guard let reading = await readYNABAgain(
                for: review,
                interestAccountIDs: interestAccountIDs,
                with: client
            ) else {
                sendResultMessage = Self.maybeSentMessage
                return nil
            }
            guard let arrived = logArrivals(
                in: reading.entries,
                planID: review.planID,
                accountID: review.accountID
            ) else { return nil }
            await clearSaverSides(arrived.saverSideIDs, planID: review.planID, with: client)
            let arrivedCount = review.prepared.sourceIDs.count { arrived.upIDs.isSuperset(of: $0) }
            if arrivedCount == review.prepared.sourceIDs.count { return reading }
            if arrivedCount > 0 {
                install(reading, accountID: review.accountID)
                var sent = review
                sent.mayHaveBeenSent = true
                replaceReview(sent)
                return nil
            }
        }
        sendResultMessage = Self.notInYNABYetMessage
        return nil
    }

    private func keepUnresolved(_ review: SendReview, ynabIDsBefore: Set<String>) {
        var unresolved = unresolvedSend ?? UnresolvedSend(planID: review.planID, accountID: review.accountID)
        for (transaction, sourceIDs) in zip(review.prepared.request.transactions, review.prepared.sourceIDs) {
            unresolved.add(.init(
                sourceIDs: sourceIDs,
                transaction: transaction,
                transferAccountID: transferAccount(for: transaction)?.id,
                knownYNABIDs: ynabIDsBefore
            ))
        }
        unresolvedSend = unresolved
    }

    /// Logs as sent what YNAB holds now of an earlier unclear send, and returns it. `ynab` has the
    /// entries of each account read. Nil when the log can't be saved.
    private func logArrivals(
        in ynab: [String: [YNABTransaction]],
        planID: String,
        accountID: String
    ) -> UnresolvedSend.Arrivals? {
        guard var unresolved = unresolvedSend,
              unresolved.planID == planID, unresolved.accountID == accountID else { return .init() }
        let arrived = unresolved.takeArrivals(in: ynab)
        guard !arrived.upIDs.isEmpty else { return .init() }
        unresolvedSend = unresolved.entries.isEmpty ? nil : unresolved
        return logAsSent(arrived.upIDs) ? arrived : nil
    }

    private func forgetUnresolvedSendOfAnotherAccount() {
        guard let unresolvedSend,
              unresolvedSend.planID != settings.ynabPlanID
                || unresolvedSend.accountID != settings.ynabAccountID else { return }
        self.unresolvedSend = nil
    }

    /// The YNAB accounts of the interest in the review and in the unresolved send.
    private func interestAccountIDs(for review: SendReview) -> Set<String> {
        var ids = Set(review.entries.compactMap(\.madeIn?.id))
        if let unresolvedSend, unresolvedSend.planID == review.planID, unresolvedSend.accountID == review.accountID {
            ids.formUnion(unresolvedSend.entries.map(\.transaction.accountID))
        }
        return ids.subtracting([review.accountID])
    }

    /// The entries of the everyday account and of those with interest, by account. All or nothing.
    private func readEntries(
        for review: SendReview,
        interestAccountIDs: Set<String>,
        with client: YNABClient
    ) async throws -> [String: [YNABTransaction]] {
        let planID = review.planID
        var starts = Dictionary(uniqueKeysWithValues: interestAccountIDs.map { ($0, interestEntriesSince) })
        starts[review.accountID] = localDate(from: resultsStartDate ?? settings.startDate)
        return try await withThrowingTaskGroup(of: (String, [YNABTransaction]).self) { group in
            for (accountID, since) in starts {
                group.addTask {
                    (accountID, try await client.fetchTransactions(planID: planID, accountID: accountID, since: since))
                }
            }
            return try await group.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
    }

    /// Nil when any of the lists can't be read.
    private func readYNABAgain(
        for review: SendReview,
        interestAccountIDs: Set<String>,
        with client: YNABClient
    ) async -> YNABReading? {
        async let entries = readEntries(for: review, interestAccountIDs: interestAccountIDs, with: client)
        async let accounts = client.fetchAccounts(planID: review.planID)
        do {
            return try await YNABReading(entries: entries, accounts: accounts)
        } catch {
            return nil
        }
    }

    /// How many of the entries of a clear success are matched in what YNAB holds now.
    private func arrivedCount(of review: SendReview, in reading: YNABReading) -> Int {
        let result = Reconciler().reconcile(
            up: upTransactions,
            ynab: reading.entries[review.accountID] ?? [],
            parameters: reconciliationParameters
        )
        let interest = matchInterest(in: updatedInterest(with: reading.entries))
        return review.selections.count {
            removalReason(rowID: $0.rowID, in: result, interest: interest) == .alreadyInYNAB
        }
    }

    private func updatedInterest(with latest: [String: [YNABTransaction]]) -> SaverInterestReading {
        var reading = interestReading
        reading.update(with: latest, since: interestEntriesSince)
        return reading
    }

    /// Shows what YNAB holds after a send. Up wasn't read, so its side and the time of the last
    /// refresh stay as they are.
    private func install(_ reading: YNABReading, accountID: String) {
        ynabTransactions = reading.entries[accountID] ?? []
        interestReading = updatedInterest(with: reading.entries)
        ynabAccounts = reading.accounts
        if let balances = accountBalances,
           let account = reading.accounts.first(where: { $0.id == accountID }) {
            accountBalances = AccountBalances(upCents: balances.upCents, ynabCents: account.balanceCents)
        }
        reconcile()
    }

    /// False when the log can't be saved; the review then stays open and says so.
    private func logAsSent(_ upIDs: some Sequence<String>) -> Bool {
        let timestamp = Date()
        for id in upIDs {
            pushedLog[id] = timestamp
        }
        do {
            try pushedLogStorage.save(pushedLog)
            return true
        } catch {
            sendResultMessage = Self.logNotSavedMessage
            return false
        }
    }

    /// The new results are installed straight away. With a `result`, the review stays open to show
    /// it, and `dismissSendResult` does the rest.
    private func closeReview(installing reading: YNABReading?, showing result: SendResult?) {
        selectedRowIDs.removeAll()
        if let reading, let review {
            install(reading, accountID: review.accountID)
        }
        if statusMessage != Self.saverSideNotClearedMessage { statusMessage = nil }
        if let result, review != nil {
            sendResult = result
            return
        }
        review = nil
        completedSendCount += 1
    }

    /// Ends the send once the card with its result has gone. Does nothing without one.
    func dismissSendResult() {
        guard sendResult != nil else { return }
        sendResult = nil
        review = nil
        completedSendCount += 1
    }

    /// The categories in a review, each once and in its order, with what its entries add up to.
    /// Ready to Assign isn't one: nothing is spent from it.
    private func usedCategories(in review: SendReview) -> [(id: String, cents: Int)] {
        var used: [(id: String, cents: Int)] = []
        for transaction in review.prepared.request.transactions {
            guard let id = transaction.categoryID, id != readyToAssign?.id else { continue }
            let cents = transaction.amount / 10
            if let index = used.firstIndex(where: { $0.id == id }) {
                used[index].cents += cents
            } else {
                used.append((id, cents))
            }
        }
        return used
    }

    /// The categories' amounts, for the reads around a send. One attempt and a few seconds at
    /// most: the check must stay close to the create, and the person is waiting. Nil if it fails.
    private nonisolated static func readCategoryBalances(
        planID: String,
        month: LocalDate,
        token: String,
        transport: any HTTPTransport
    ) async -> [String: YNABCategoryBalance]? {
        let client = YNABClient(
            token: token,
            httpClient: RetryingHTTPClient(transport: transport, maximumAttempts: 1)
        )
        return await withTaskGroup(of: [String: YNABCategoryBalance]?.self) { group in
            group.addTask { try? await client.fetchCategoryBalances(planID: planID, month: month) }
            group.addTask {
                try? await Task.sleep(for: .seconds(5))
                return nil
            }
            defer { group.cancelAll() }
            return await group.next() ?? nil
        }
    }

    /// Reads what the categories have left once everything in the review has arrived. Nil when
    /// there is nothing to show: no categories, or their amounts can't be read.
    private func readSendResult(
        of review: SendReview,
        since before: [String: YNABCategoryBalance],
        month: LocalDate,
        token: String
    ) async -> SendResult? {
        let used = usedCategories(in: review)
        guard !used.isEmpty,
              var after = await Self.readCategoryBalances(
                  planID: review.planID, month: month, token: token, transport: transport
              ) else { return nil }
        // YNAB can take a moment to count what it has just saved.
        let moving = used.filter { $0.cents != 0 }
        if !moving.isEmpty, moving.allSatisfy({ before[$0.id] != nil && after[$0.id]?.cents == before[$0.id]?.cents }) {
            await pause(.seconds(3))
            after = await Self.readCategoryBalances(
                planID: review.planID, month: month, token: token, transport: transport
            ) ?? after
        }
        categoryBalances = after
        let categories = used.compactMap { category in
            after[category.id].map {
                CategoryChange(
                    id: category.id,
                    name: categoryName(for: category.id),
                    balance: $0,
                    previousCents: before[category.id]?.cents
                )
            }
        }
        return categories.isEmpty ? nil : SendResult(count: review.rows.count, categories: categories)
    }

    /// Reconciles the Up transactions in memory against what YNAB holds now. True when the
    /// reviewed request would come out the same. Otherwise the new results are installed and the
    /// review is replaced by one without the rows that can't be sent any more, to be confirmed
    /// again.
    private func isStillCurrent(_ review: SendReview, against latest: [String: [YNABTransaction]]) -> Bool {
        let everyday = latest[review.accountID] ?? []
        let result = Reconciler().reconcile(
            up: upTransactions,
            ynab: everyday,
            parameters: reconciliationParameters
        )
        let latestInterest = updatedInterest(with: latest)
        let prepared = preparedSend(
            for: review.selections,
            reconciliation: result,
            interest: matchInterest(in: latestInterest),
            accountID: review.accountID
        )
        if result.totals.identityHolds,
           prepared.request == review.prepared.request,
           prepared.sourceIDs == review.prepared.sourceIDs {
            return true
        }

        ynabTransactions = everyday
        interestReading = latestInterest
        installReconciliation(result)
        replaceReview(review)
        return false
    }

    /// Replaces the review by one without the rows that can't be sent any more, from the results
    /// just installed.
    private func replaceReview(_ review: SendReview) {
        guard let reconciliation else { return }
        if let balanceWarning {
            sendResultMessage = balanceWarning
            return
        }
        let prepared = preparedSend(
            for: review.selections,
            reconciliation: reconciliation,
            interest: interestOutcome,
            accountID: review.accountID
        )
        // A row's id is the last of its Up ids: its own, or the repayment of a shared cost.
        let stillSendable = Set(prepared.sourceIDs.compactMap(\.last))
        var reasons: [String: RemovedRow.Reason] = [:]
        for (selection, entry) in zip(review.selections, review.entries)
        where !stillSendable.contains(selection.rowID) {
            // Logged since the review was made: it arrived, whatever it is matched to.
            reasons[entry.id] = pushedLog[selection.rowID] != nil
                ? .alreadyInYNAB
                : removalReason(rowID: selection.rowID, in: reconciliation, interest: interestOutcome)
        }
        let removed = Self.removedRows(from: review, reasons: reasons)
        guard let updated = makeReview(
            id: review.id,
            prepared: prepared,
            selections: review.selections.filter { stillSendable.contains($0.rowID) },
            planID: review.planID,
            accountID: review.accountID,
            removed: review.removed + removed,
            mayHaveBeenSent: review.mayHaveBeenSent
        ) else {
            sendResultMessage = review.mayHaveBeenSent ? Self.maybeSentMessage : Self.checkFailedMessage
            return
        }
        self.review = updated
        if removed.isEmpty {
            let nothingSent = review.mayHaveBeenSent ? "" : " Nothing was sent."
            sendResultMessage = "These changed after YNAB was checked.\(nothingSent) Check them and send again."
        }
    }

    /// The rows taken out, by entry id. A covered purchase stays one row only when both halves
    /// went for the same reason; otherwise each half is an ordinary row.
    private static func removedRows(
        from review: SendReview,
        reasons: [String: RemovedRow.Reason]
    ) -> [RemovedRow] {
        review.rows.flatMap { row -> [RemovedRow] in
            let halves = [row.id, row.coverID].compactMap { id in review.entries.first { $0.id == id } }
            let gone = halves.compactMap { half in reasons[half.id].map { RemovedRow(row: half, reason: $0) } }
            if gone.count == halves.count, let reason = gone.first?.reason,
               gone.allSatisfy({ $0.reason == reason }) {
                return [RemovedRow(row: row, reason: reason)]
            }
            return gone.map { removed in
                var removed = removed
                removed.otherHalfID = halves.first { $0.id != removed.id && reasons[$0.id] == nil }?.id
                return removed
            }
        }
    }

    private func removalReason(
        rowID: String,
        in result: Reconciliation,
        interest: SaverInterestOutcome
    ) -> RemovedRow.Reason {
        if interest.matched.contains(where: { $0.upID == rowID }) { return .alreadyInYNAB }
        if interest.corrections.contains(where: { $0.upID == rowID }) { return .differentAmount }
        if result.matched.contains(where: { $0.upID == rowID })
            || result.splitsInYNAB.contains(where: { $0.depositID == rowID }) {
            return .alreadyInYNAB
        }
        if result.amends.contains(where: { $0.upID == rowID || $0.repaymentID == rowID }) {
            return .differentAmount
        }
        return .changed
    }

    /// The message for a failed request while sending. A rejected token is never retried here:
    /// the next attempt renews it, after the person confirms again.
    private func sendFailureMessage(for error: Error, otherwise fallback: String) -> String {
        switch error as? NetworkError {
        case .invalidToken:
            markYNABSessionExpired()
            let message = hasYNABRefreshToken ? Self.sendNeededRenewalMessage : Self.signInRequiredMessage
            statusMessage = message
            return message
        case .wrongPlanOrAccount:
            return "The YNAB plan or account could not be found."
        default:
            return fallback
        }
    }

    /// True when YNAB certainly saved nothing: it refused the request, or never got it.
    private static func wasRefused(_ error: Error) -> Bool {
        switch error {
        case NetworkError.clientFailure, NetworkError.rateLimited, NetworkError.invalidURL,
             NetworkError.invalidToken, NetworkError.wrongPlanOrAccount:
            return true
        case let error as URLError:
            let neverConnected: [URLError.Code] = [
                .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed
            ]
            return neverConnected.contains(error.code)
        default:
            return false
        }
    }

    func clearPushedLog() {
        do {
            pushedLog = [:]
            try pushedLogStorage.save([:])
            pushedLogNeedsReset = false
            // Interest that was sent can be back among the payments to enter.
            untickPartlySelectedInterest()
            statusMessage = "Pushed log cleared."
        } catch {
            statusMessage = "The pushed log could not be cleared."
        }
    }

    func installFixture(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        categories: [YNABCategoryGroup],
        payees: [String],
        partnerHandles: String = "$partner_handle",
        readyToAssign: YNABCategory? = nil,
        upAccounts: [UpAccountSummary] = [],
        ynabAccounts: [YNABAccountSummary] = [],
        history: [YNABTransaction]? = nil,
        interest: SaverInterestReading = SaverInterestReading(),
        categoryBalances: [String: YNABCategoryBalance] = [:]
    ) {
        upTransactions = up
        ynabTransactions = ynab
        interestReading = interest
        self.categories = categories
        self.categoryBalances = categoryBalances
        self.payees = payees
        self.readyToAssign = readyToAssign
        self.upAccounts = upAccounts
        self.ynabAccounts = ynabAccounts
        learnCategories(from: history ?? ynab)
        settings.ynabPlanID = "fixture-plan"
        settings.ynabAccountID = "fixture-account"
        settings.partnerHandles = partnerHandles
        reconciledStartDate = settings.startDate
        resultsStartDate = settings.startDate
        reconcile()
    }

    private var reconciliationParameters: ReconciliationParameters {
        ReconciliationParameters(
            tolerance: settings.tolerance,
            reimbursementWindow: settings.reimbursementWindow,
            settleWindow: settings.settleWindow,
            amendToleranceCents: settings.amendToleranceCents,
            amendDays: settings.amendDays,
            scoreFloor: settings.scoreFloor,
            shortlistSize: settings.shortlistSize,
            partners: settings.partners,
            heldStatus: settings.heldStatus,
            splitDecisions: splitDecisions,
            sharedAccount: settings.sharedAccount,
            transferLinks: saverDirectory.transferLinks,
            unlinkedSavers: Set(saverDirectory.unlinkedSavers.map(\.id)),
            sentIDs: Set(pushedLog.keys)
        )
    }

    private func setRefreshProgress(_ progress: RefreshProgress, operationID: UUID) {
        guard refreshID == operationID else { return }
        refreshProgress = progress
    }

    private static func performRefresh(
        upToken: String,
        ynabToken: String,
        planID: String,
        accountID: String,
        upAccountID: String?,
        since: LocalDate,
        historySince: LocalDate,
        month: LocalDate,
        timeZone: TimeZone,
        parameters: ReconciliationParameters,
        saverLinks: [String: SaverLink],
        readsInterest: Bool,
        transport: any HTTPTransport,
        progress: @escaping @Sendable (RefreshProgress) async -> Void
    ) async throws -> RefreshOutput {
        try await withOverallTimeout {
            let cache = try DiskResponseCache()
            let httpClient = RetryingHTTPClient(transport: transport)
            // The App Review token swaps in demo Up data; YNAB stays real.
            let upClient: any UpClientProtocol = ReviewDemo.isReviewToken(upToken)
                ? ReviewUpClient()
                : UpClient(token: upToken, httpClient: httpClient, cache: cache)
            let ynabClient = YNABClient(token: ynabToken, httpClient: httpClient, cache: cache)

            async let fetchedUpBalance = upClient.fetchBalanceCents(accountID: upAccountID)
            async let fetchedYNABBalance = ynabCall {
                try await ynabClient.fetchBalanceCents(planID: planID, accountID: accountID)
            }
            async let fetchedUp = upClient.fetchTransactions(
                since: since,
                timeZone: timeZone,
                accountID: upAccountID
            ) { upProgress in
                await progress(.fetchingUp(
                    pages: upProgress.pagesFetched,
                    transactions: upProgress.transactionsFetched
                ))
            }
            async let fetchedYNAB = ynabCall {
                try await ynabClient.fetchTransactions(planID: planID, accountID: accountID, since: since)
            }
            // Suggestions are a convenience, so a failure here never fails the refresh. No cache:
            // this must not replace the cached entries being reconciled.
            async let fetchedHistory = try? await YNABClient(token: ynabToken, httpClient: httpClient)
                .fetchTransactions(planID: planID, accountID: accountID, since: historySince)
            async let fetchedCategories = ynabCall { try await ynabClient.fetchCategories(planID: planID) }
            // Without these the category card only lacks its amounts.
            async let fetchedCategoryBalances = try? await YNABClient(token: ynabToken, httpClient: httpClient)
                .fetchCategoryBalances(planID: planID, month: month)
            async let fetchedPayees = ynabCall { try await ynabClient.fetchPayees(planID: planID) }
            async let fetchedUpAccounts = upClient.fetchAccounts()
            async let fetchedYNABAccounts = ynabCall { try await ynabClient.fetchAccounts(planID: planID) }

            let (upBalance, ynabBalance, up, ynab, categories, payeeNames) = try await (
                fetchedUpBalance,
                fetchedYNABBalance,
                fetchedUp,
                fetchedYNAB,
                fetchedCategories,
                fetchedPayees
            )
            let (upAccounts, ynabAccounts) = try await (fetchedUpAccounts, fetchedYNABAccounts)
            let history = await fetchedHistory ?? ynab
            let categoryBalances = await fetchedCategoryBalances ?? [:]
            // The links depend on which YNAB accounts are open now.
            var parameters = parameters
            let directory = SaverDirectory(
                upAccountID: upAccountID ?? "",
                ynabAccountID: accountID,
                upAccounts: upAccounts,
                ynabAccounts: ynabAccounts,
                links: saverLinks
            )
            parameters.transferLinks = directory.transferLinks
            parameters.unlinkedSavers = Set(directory.unlinkedSavers.map(\.id))
            let interest: SaverInterestReading? = if readsInterest {
                try await readInterest(
                    links: directory.linkedSavers.map { ($0.saver.id, $0.ynabAccountID) },
                    // No cache, as for the history.
                    upClient: UpClient(token: upToken, httpClient: httpClient),
                    ynabClient: YNABClient(token: ynabToken, httpClient: httpClient),
                    planID: planID,
                    since: since,
                    entriesSince: min(historySince, since.adding(days: -parameters.tolerance)),
                    timeZone: timeZone
                )
            } else {
                SaverInterestReading()
            }
            try Task.checkCancellation()
            await progress(.reconciling(up: up.count, ynab: ynab.count))
            let reconciliation = try Reconciler().reconcileCancellable(
                up: up,
                ynab: ynab,
                parameters: parameters
            ) { comparisonProgress in
                Task {
                    await progress(.comparing(comparisonProgress))
                }
            }
            try Task.checkCancellation()
            return RefreshOutput(
                up: up,
                ynab: ynab,
                history: history,
                categories: categories,
                categoryBalances: categoryBalances,
                payees: payeeNames,
                upAccounts: upAccounts,
                ynabAccounts: ynabAccounts,
                accountBalances: AccountBalances(
                    upCents: upBalance,
                    ynabCents: ynabBalance
                ),
                reconciliation: reconciliation,
                interest: interest
            )
        }
    }

    /// The interest of each linked Saver, and the entries of the YNAB accounts of those that have
    /// some. Nil when any of it can't be read, which never fails the refresh; a rejected YNAB
    /// token and a cancellation still do.
    private nonisolated static func readInterest(
        links: [(saverID: String, ynabAccountID: String)],
        upClient: UpClient,
        ynabClient: YNABClient,
        planID: String,
        since: LocalDate,
        entriesSince: LocalDate,
        timeZone: TimeZone
    ) async throws -> SaverInterestReading? {
        do {
            let payments = try await withThrowingTaskGroup(of: (String, [UpTransaction]).self) { group in
                for link in links {
                    group.addTask {
                        let all = try await upClient.fetchTransactions(
                            since: since,
                            timeZone: timeZone,
                            accountID: link.saverID
                        )
                        return (link.saverID, all.filter(SaverInterest.isInterest))
                    }
                }
                return try await group.reduce(into: [String: [UpTransaction]]()) { result, saver in
                    if !saver.1.isEmpty { result[saver.0] = saver.1 }
                }
            }
            let accountIDs = Set(links.filter { payments[$0.saverID] != nil }.map(\.ynabAccountID))
            let entries = try await withThrowingTaskGroup(of: (String, [YNABTransaction]).self) { group in
                for accountID in accountIDs {
                    group.addTask {
                        (accountID, try await ynabCall {
                            try await ynabClient.fetchTransactions(
                                planID: planID,
                                accountID: accountID,
                                since: entriesSince
                            )
                        })
                    }
                }
                return try await group.reduce(into: [String: [YNABTransaction]]()) { $0[$1.0] = $1.1 }
            }
            return SaverInterestReading(payments: payments, entries: entries)
        } catch RefreshFailure.ynabUnauthorized {
            throw RefreshFailure.ynabUnauthorized
        } catch {
            try Task.checkCancellation()
            return nil
        }
    }

    /// Runs a YNAB request and tells a rejected YNAB token apart from a rejected Up token.
    private nonisolated static func ynabCall<T: Sendable>(
        _ operation: @Sendable () async throws -> T
    ) async throws -> T {
        do {
            return try await operation()
        } catch NetworkError.invalidToken {
            throw RefreshFailure.ynabUnauthorized
        }
    }

    private static func withOverallTimeout<T: Sendable>(
        operation: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(for: .seconds(180))
                throw RefreshFailure.overallTimeout
            }
            defer { group.cancelAll() }
            guard let result = try await group.next() else {
                throw CancellationError()
            }
            return result
        }
    }

    private func reconcile() {
        let result = Reconciler().reconcile(
            up: upTransactions,
            ynab: ynabTransactions,
            parameters: reconciliationParameters
        )
        installReconciliation(result)
    }

    private func installReconciliation(_ result: Reconciliation) {
        reconciliation = result
        interestOutcome = matchInterest(in: interestReading)
        balanceWarning = result.totals.identityHolds
            ? nil
            : "The action totals do not equal the Up–YNAB difference. Do not send anything."
        if result.totals.identityHolds {
            selectedRowIDs.formIntersection(
                Set((sendableRows.filter(isReadyToSend) + interestToEnter).map(\.id))
            )
            tickCoversWithTheirPurchases()
            untickPartlySelectedInterest()
        } else {
            selectedRowIDs.removeAll()
        }
    }

    /// A covered purchase is one row with one tick, and the purchase decides it.
    private func tickCoversWithTheirPurchases() {
        for (purchaseID, cover) in covers(in: entryRows) {
            if selectedRowIDs.contains(purchaseID) {
                selectedRowIDs.insert(cover.upID)
            } else {
                selectedRowIDs.remove(cover.upID)
            }
        }
    }

    private func addRow(_ action: AddAction) -> ActionRow? {
        guard let transaction = transaction(upID: action.upID) else { return nil }
        let transfer: SaverTransfer?
        let detail: String
        if let accountID = action.transferYNABAccountID {
            transfer = .linked(
                ynabAccountID: accountID,
                accountName: saverDirectory.ynabAccountName(id: accountID) ?? "Saver"
            )
            detail = "Transfer"
        } else if case let .unlinkedSaver(name) = saverDirectory.move(to: transaction.transferAccountID) {
            transfer = .unlinkedSaver(name: name)
            detail = "This Saver isn't linked yet"
        } else {
            transfer = nil
            detail = action.cents > 0 ? "Money in" : "Ready to enter"
        }
        let isSendable = if case .unlinkedSaver = transfer { false } else { true }
        return ActionRow(
            id: action.upID,
            kind: .add,
            title: transaction.description,
            detail: detail,
            date: action.date,
            balanceEffectCents: action.cents,
            isSendable: isSendable,
            transfer: transfer
        )
    }

    private func shareRow(_ block: ShareBlock) -> ActionRow? {
        guard let deposit = transaction(upID: block.depositID) else { return nil }
        let chosen = block.chosenPurchaseID.flatMap(transaction)
        let title = chosen?.description ?? deposit.description
        let detail: String
        if chosen != nil {
            detail = "Paired with repayment from \(deposit.description)"
        } else if block.tied {
            detail = "Two purchases fit equally. Choose one."
        } else {
            detail = "What was this for?"
        }
        return ActionRow(
            id: block.depositID,
            kind: .share,
            title: title,
            detail: detail,
            date: chosen?.date ?? deposit.date,
            balanceEffectCents: block.yourShareCents ?? block.depositCents,
            isSendable: chosen != nil
        )
    }

    private func amendRow(_ correction: AmountCorrection) -> ActionRow? {
        guard let transaction = transaction(upID: correction.upID) else { return nil }
        let repayment = correction.repaymentID.flatMap(transaction(upID:))
        let cause: AmendCause
        if let repayment {
            let info = RepaymentInfo(
                date: repayment.date,
                description: repayment.description,
                cents: repayment.money.cents
            )
            cause = correction.upCents == 0 ? .repaidInFull(info) : .repaidHalf(info)
        } else if transaction.heldCents == correction.ynabCents {
            cause = .settledDifferently(heldCents: correction.ynabCents)
        } else {
            cause = .typo
        }
        return ActionRow(
            id: correction.upID,
            kind: .amend,
            title: transaction.description,
            detail: cause.shortLabel,
            date: transaction.date,
            balanceEffectCents: correction.deltaCents,
            isSendable: false,
            ynabEntry: ynabEntry(id: correction.ynabID, cents: correction.ynabCents),
            amend: AmendDetail(
                cause: cause,
                correctedCents: correction.upCents,
                differenceCents: correction.deltaCents
            )
        )
    }

    private func queryRow(_ query: QueryAction) -> ActionRow? {
        guard let transaction = ynabTransactions.first(where: { $0.id == query.ynabID }) else { return nil }
        return ActionRow(
            id: query.ynabID,
            kind: .query,
            title: transaction.payeeName,
            detail: "No matching Up transaction",
            date: query.date,
            balanceEffectCents: -query.cents,
            isSendable: false,
            ynabEntry: ynabEntry(id: query.ynabID, cents: query.cents)
        )
    }

    private func ynabEntry(id: String, cents: Int) -> YNABEntry? {
        guard let transaction = ynabTransactions.first(where: { $0.id == id }) else { return nil }
        return YNABEntry(
            date: transaction.date,
            payee: transaction.payeeName,
            category: transaction.categoryName,
            cents: cents
        )
    }

    private func loadTokens() {
        do {
            upToken = try credentials.value(for: .upToken) ?? ""
            ynabToken = try credentials.value(for: .ynabToken) ?? ""
            ynabRefreshToken = try credentials.value(for: .ynabRefreshToken) ?? ""
        } catch {
            statusMessage = "Stored credentials could not be read."
        }
    }

    private func loadPushedLog() {
        do {
            pushedLog = try pushedLogStorage.load()
            pushedLogNeedsReset = false
        } catch {
            pushedLog = [:]
            pushedLogNeedsReset = true
            statusMessage = "The pushed log could not be read. Sending is disabled until it is cleared."
        }
    }

    /// Nothing is written until the question has been answered.
    private func persistSaverSideAnswer() {
        guard let answer = settings.clearSaverSide else { return }
        defaults.set(answer, forKey: DefaultsKey.clearSaverSide)
    }

    private func persistSaverInterestAnswer() {
        guard let answer = settings.saverInterest else { return }
        defaults.set(answer, forKey: DefaultsKey.saverInterest)
    }

    private func persistParameters() {
        defaults.set(settings.partnerHandles, forKey: DefaultsKey.partners)
        defaults.set(settings.sharedAccount, forKey: DefaultsKey.sharedAccount)
        defaults.set(settings.tolerance, forKey: DefaultsKey.tolerance)
        defaults.set(settings.reimbursementWindow, forKey: DefaultsKey.reimbursementWindow)
        defaults.set(settings.settleWindow, forKey: DefaultsKey.settleWindow)
        defaults.set(settings.amendToleranceCents, forKey: DefaultsKey.amendTolerance)
        defaults.set(settings.amendDays, forKey: DefaultsKey.amendDays)
        defaults.set(settings.scoreFloor, forKey: DefaultsKey.scoreFloor)
        defaults.set(settings.shortlistSize, forKey: DefaultsKey.shortlistSize)
        defaults.set(settings.heldStatus, forKey: DefaultsKey.heldStatus)
        defaults.set(settings.dryRun, forKey: DefaultsKey.dryRun)
        persistSaverSideAnswer()
        persistSaverInterestAnswer()
    }

    private static func loadSettings(
        defaults: UserDefaults,
        accountSettings: AccountSettingsStore
    ) -> ReconcileSettings {
        var settings = ReconcileSettings.defaults()
        settings.ynabPlanID = accountSettings.ynabPlanID ?? ""
        settings.ynabAccountID = accountSettings.ynabAccountID ?? ""
        settings.upAccountID = accountSettings.upAccountID ?? ""
        settings.partnerHandles = defaults.string(forKey: DefaultsKey.partners) ?? ""
        settings.sharedAccount = defaults.bool(forKey: DefaultsKey.sharedAccount)
        settings.tolerance = positive(defaults.integer(forKey: DefaultsKey.tolerance), fallback: 7)
        settings.reimbursementWindow = positive(defaults.integer(forKey: DefaultsKey.reimbursementWindow), fallback: 14)
        settings.settleWindow = positive(defaults.integer(forKey: DefaultsKey.settleWindow), fallback: 30)
        settings.amendToleranceCents = positive(defaults.integer(forKey: DefaultsKey.amendTolerance), fallback: 100)
        settings.amendDays = positive(defaults.integer(forKey: DefaultsKey.amendDays), fallback: 3)
        settings.scoreFloor = positive(defaults.integer(forKey: DefaultsKey.scoreFloor), fallback: 25)
        settings.shortlistSize = positive(defaults.integer(forKey: DefaultsKey.shortlistSize), fallback: 5)
        settings.heldStatus = defaults.string(forKey: DefaultsKey.heldStatus) ?? "cleared"
        settings.dryRun = defaults.bool(forKey: DefaultsKey.dryRun)
        // Missing in what earlier versions saved: not asked yet.
        settings.clearSaverSide = defaults.object(forKey: DefaultsKey.clearSaverSide) as? Bool
        settings.saverInterest = defaults.object(forKey: DefaultsKey.saverInterest) as? Bool
        return settings
    }

    private static func positive(_ value: Int, fallback: Int) -> Int {
        value > 0 ? value : fallback
    }

    private func localDate(from date: Date) -> LocalDate {
        let components = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return try! LocalDate(
            year: components.year!,
            month: components.month!,
            day: components.day!
        )
    }

    private var sendableRows: [ActionRow] {
        entryGroups.flatMap { $0.rows.sorted { $0.date > $1.date } }.filter(\.isSendable)
    }

    private func sourceIDs(for row: ActionRow) -> [String] {
        guard row.kind == .share,
              let block = reconciliation?.shareBlocks.first(where: { $0.depositID == row.id }),
              let purchaseID = block.chosenPurchaseID else {
            return [row.id]
        }
        return [purchaseID, block.depositID]
    }

    private func categoryName(for id: String) -> String {
        if let readyToAssign, readyToAssign.id == id { return readyToAssign.name }
        return categories.lazy.flatMap(\.categories).first(where: { $0.id == id })?.name ?? id
    }
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}
