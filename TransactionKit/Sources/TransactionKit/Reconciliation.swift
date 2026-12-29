import Foundation

public struct ReconciliationParameters: Equatable, Sendable {
    public var tolerance: Int
    public var reimbursementWindow: Int
    public var settleWindow: Int
    public var amendToleranceCents: Int
    public var amendDays: Int
    public var scoreFloor: Int
    public var shortlistSize: Int
    public var partners: [String]
    public var heldStatus: String
    public var splitDecisions: [String: SplitDecision]
    /// A joint account: nobody repays anybody, so every shared-cost pass
    /// (1s, 1p, 3, 4, 4f, 5, 4r) is skipped and `partners` and
    /// `splitDecisions` are ignored.
    public var sharedAccount: Bool
    /// Up account id to YNAB account id, for the Savers that YNAB tracks. A
    /// move to or from one of them is a transfer (pass 1t).
    public var transferLinks: [String: String]
    /// Up account ids of the owner's Savers that aren't linked. A move to or
    /// from one can match a YNAB row, but is never a bill or a repayment.
    public var unlinkedSavers: Set<String>
    /// Up transactions known to have been entered in YNAB by the app. At the
    /// same date gap they go first in passes 1t, 1a, 1p and 1b, so that an
    /// entry isn't matched to an equal purchase that was never sent. They
    /// never make or reject a pair.
    public var sentIDs: Set<String>

    public init(
        tolerance: Int = 7,
        reimbursementWindow: Int = 14,
        settleWindow: Int = 30,
        amendToleranceCents: Int = 100,
        amendDays: Int = 3,
        scoreFloor: Int = 25,
        shortlistSize: Int = 5,
        partners: [String] = [],
        heldStatus: String = "cleared",
        splitDecisions: [String: SplitDecision] = [:],
        sharedAccount: Bool = false,
        transferLinks: [String: String] = [:],
        unlinkedSavers: Set<String> = [],
        sentIDs: Set<String> = []
    ) {
        self.tolerance = tolerance
        self.reimbursementWindow = reimbursementWindow
        self.settleWindow = settleWindow
        self.amendToleranceCents = amendToleranceCents
        self.amendDays = amendDays
        self.scoreFloor = scoreFloor
        self.shortlistSize = shortlistSize
        self.partners = partners
        self.heldStatus = heldStatus
        self.splitDecisions = splitDecisions
        self.sharedAccount = sharedAccount
        self.transferLinks = transferLinks
        self.unlinkedSavers = unlinkedSavers
        self.sentIDs = sentIDs
    }
}

public enum SplitDecision: Equatable, Sendable {
    case automatic
    case purchase(id: String)
    case notASplit
}

public struct Reconciliation: Equatable, Sendable {
    public let matched: [DirectMatch]
    public let reversals: [ZeroNetPair]
    public let splitsInYNAB: [ExistingSplit]
    public let repaid: [ZeroNetPair]
    public let shareBlocks: [ShareBlock]
    public let amends: [AmountCorrection]
    public let adds: [AddAction]
    public let queries: [QueryAction]
    public let totals: ReconciliationTotals
    public let inputCounts: InputCounts
    public let warnings: [ReconciliationWarning]

    public struct InputCounts: Equatable, Sendable {
        public let up: Int
        public let ynab: Int
    }
}

public struct DirectMatch: Equatable, Sendable {
    public let upID: String
    public let ynabID: String
    public let cents: Int
    public let dayGap: Int
}

public struct ZeroNetPair: Equatable, Sendable {
    public let purchaseID: String
    public let creditID: String
    public let cents: Int
}

public struct ExistingSplit: Equatable, Sendable {
    public let ynabID: String
    public let purchaseID: String
    public let depositID: String
    public let yourShareCents: Int
}

public struct ShareCandidate: Equatable, Sendable {
    public let purchaseID: String
    public let purchaseCents: Int
    public let score: Int
    public let band: Int?
    public var jointBest: Bool
    public let yourShareCents: Int
    public let reasons: [String]
}

public struct ShareBlock: Equatable, Sendable {
    public let depositID: String
    public let depositCents: Int
    public var chosenPurchaseID: String?
    public var yourShareCents: Int?
    public var tied: Bool
    public var candidates: [ShareCandidate]
}

public struct AmountCorrection: Equatable, Sendable {
    public let ynabID: String
    public let upID: String
    public let ynabCents: Int
    public let upCents: Int
    public let deltaCents: Int
    /// Set when the correction exists because a partner repaid a bill that
    /// YNAB holds at the full price. For half (pass 4f), `upCents` is your
    /// share; for a full repayment (pass 4r), `upCents == 0`.
    public var repaymentID: String? = nil
}

public struct AddAction: Equatable, Sendable {
    public let upID: String
    public let cents: Int
    public let date: LocalDate
    public let status: String
    public let cleared: String
    /// The linked YNAB account on the other side, when this is a transfer.
    public var transferYNABAccountID: String? = nil
}

public struct QueryAction: Equatable, Sendable {
    public let ynabID: String
    public let cents: Int
    public let date: LocalDate
}

public struct ReconciliationTotals: Equatable, Sendable {
    public let upTotalCents: Int
    public let ynabTotalCents: Int
    public let gapCents: Int
    public let addTotalCents: Int
    public let shareTotalCents: Int
    public let unassignedRepaymentTotalCents: Int
    public let amendTotalCents: Int
    public let queryTotalCents: Int

    public var actionTotalCents: Int {
        addTotalCents + shareTotalCents + unassignedRepaymentTotalCents
            + amendTotalCents + queryTotalCents
    }

    public var identityHolds: Bool {
        actionTotalCents == gapCents
    }
}

public struct ReconciliationProgress: Equatable, Sendable {
    public enum Pass: String, Equatable, Sendable {
        case directMatches = "Matching identical amounts"
        case reversals = "Finding reversals and refunds"
        case existingSplits = "Finding existing YNAB splits"
        case sharedCosts = "Ranking shared costs"
        case repayments = "Finding repayments"
        case corrections = "Finding amount corrections"
    }

    public let pass: Pass
    public let passNumber: Int
    public let passCount: Int
    public let completedUnits: Int
    public let totalUnits: Int

    public init(
        pass: Pass,
        passNumber: Int,
        passCount: Int,
        completedUnits: Int,
        totalUnits: Int
    ) {
        self.pass = pass
        self.passNumber = passNumber
        self.passCount = passCount
        self.completedUnits = completedUnits
        self.totalUnits = totalUnits
    }

    public var percentComplete: Int {
        let completedPasses = max(0, passNumber - 1)
        let withinPass = totalUnits > 0
            ? min(100, max(0, completedUnits * 100 / totalUnits))
            : 100
        return min(100, (completedPasses * 100 + withinPass) / max(passCount, 1))
    }
}

public struct Reconciler: Sendable {
    public init() {}

    public func reconcile(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        parameters: ReconciliationParameters
    ) -> Reconciliation {
        try! reconcile(
            up: up,
            ynab: ynab,
            parameters: parameters,
            checkCancellation: {}
        )
    }

    public func reconcileCancellable(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        parameters: ReconciliationParameters,
        progress: @escaping @Sendable (ReconciliationProgress) -> Void = { _ in }
    ) throws -> Reconciliation {
        try reconcile(
            up: up,
            ynab: ynab,
            parameters: parameters,
            checkCancellation: { try Task.checkCancellation() },
            progress: progress
        )
    }

    private func reconcile(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        parameters: ReconciliationParameters,
        checkCancellation: () throws -> Void,
        progress: @escaping @Sendable (ReconciliationProgress) -> Void = { _ in }
    ) throws -> Reconciliation {
        let filteredYNAB = ynab.filter { !$0.deleted }
        var warnings: [ReconciliationWarning] = []
        for transaction in filteredYNAB {
            warnings.append(contentsOf: transaction.moneyConversion.warnings)
        }
        if parameters.partners.isEmpty, !parameters.sharedAccount {
            warnings.append(.noPartnersConfigured)
        }

        // Pass 1t: a move to or from a linked Saver matches only a YNAB
        // transfer to that same account. What is left on either side is held
        // back from every pass but 6, so a move never pairs with a purchase
        // or an entry made as spending (SPEC §3, §8).
        let transfers = try matchTransfers(
            up: up,
            ynab: filteredYNAB,
            links: parameters.transferLinks,
            tolerance: parameters.tolerance,
            sentIDs: parameters.sentIDs,
            checkCancellation: checkCancellation
        )

        // Pass 1 runs in stages. Matches and shared costs already in YNAB
        // whose names agree go first, claimed together with payments to a
        // partner, closest date first, then held-amount corrections, and only
        // then pairs on amount alone. Otherwise a YNAB row holding your half
        // of one bill is claimed by an unrelated purchase of the same amount,
        // or by a same-merchant bill a week away (SPEC §3, §8).
        let directProgress = passProgress(.directMatches, number: 1, reporter: progress)
        let namedFirst = try matchNamedDirectAndSplits(
            up: transfers.ordinaryUp,
            ynab: transfers.ordinaryYNAB,
            tolerance: parameters.tolerance,
            reimbursementWindow: parameters.reimbursementWindow,
            partners: parameters.partners,
            sharedAccount: parameters.sharedAccount,
            unlinkedSavers: parameters.unlinkedSavers,
            sentIDs: parameters.sentIDs,
            checkCancellation: checkCancellation,
            progress: directProgress
        )
        let named = namedFirst.direct
        let namedSplits = namedFirst.splits
        let held = try matchHeldAmounts(
            up: namedFirst.remainingUp,
            ynab: namedFirst.remainingYNAB,
            tolerance: parameters.tolerance,
            checkCancellation: checkCancellation
        )
        let direct = try matchDirect(
            up: held.remainingUp,
            ynab: held.remainingYNAB,
            tolerance: parameters.tolerance,
            requireAlikeNames: false,
            sentIDs: parameters.sentIDs,
            checkCancellation: checkCancellation,
            progress: directProgress
        )
        // The owner's own money moving to or from a Saver is never a bill or a
        // repayment, so what pass 1 leaves of it skips passes 2 to 4r.
        let saverMoves = direct.remainingUp.filter { isSaverMove($0, savers: parameters.unlinkedSavers) }
        let reversals = try matchZeroNet(
            up: direct.remainingUp.filter { !isSaverMove($0, savers: parameters.unlinkedSavers) },
            window: parameters.reimbursementWindow,
            requireSameMerchant: true,
            partners: nil,
            checkCancellation: checkCancellation,
            progress: passProgress(.reversals, number: 2, reporter: progress)
        )
        let existingProgress = passProgress(.existingSplits, number: 3, reporter: progress)
        let existing: ExistingResult
        if parameters.sharedAccount {
            existing = .init(matches: [], remainingUp: reversals.remaining, remainingYNAB: direct.remainingYNAB)
            existingProgress(0, 0)
        } else {
            existing = try matchExistingSplits(
                up: reversals.remaining,
                ynab: direct.remainingYNAB,
                tolerance: parameters.tolerance,
                reimbursementWindow: parameters.reimbursementWindow,
                requireAlikeNames: false,
                checkCancellation: checkCancellation,
                progress: existingProgress
            )
        }
        let sharedCostProgress = passProgress(.sharedCosts, number: 4, reporter: progress)
        var shortlisted: ShortlistResult
        if parameters.sharedAccount {
            shortlisted = .init(blocks: [], claimedIDs: [])
            sharedCostProgress(0, 0)
        } else {
            shortlisted = try buildShareBlocks(
                up: existing.remainingUp,
                parameters: parameters,
                checkCancellation: checkCancellation,
                progress: sharedCostProgress
            )
        }

        // A repayment left without a convincing unentered bill may be half of
        // one already in YNAB at the full price: that row needs correcting.
        let upByID = Dictionary(up.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let ynabByID = Dictionary(filteredYNAB.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let matchedPairs: [(UpTransaction, YNABTransaction)] = (named + direct.matches).compactMap { match in
            guard let bank = upByID[match.upID], let budget = ynabByID[match.ynabID],
                  !isSaverMove(bank, savers: parameters.unlinkedSavers) else { return nil }
            return (bank, budget)
        }
        let blockIDs = Set(shortlisted.blocks.map(\.depositID))
        let openBlockIDs = Set(shortlisted.blocks.filter { $0.chosenPurchaseID == nil && !$0.tied }.map(\.depositID))
        let fullPriceDeposits = parameters.sharedAccount ? [] : existing.remainingUp.filter { deposit in
            let decision = parameters.splitDecisions[deposit.id]
            return deposit.money.cents > 0
                && isPartner(deposit, partners: parameters.partners)
                && deposit.transactionType != "Refund"
                && (decision == nil || decision == .automatic)
                && (openBlockIDs.contains(deposit.id) || !blockIDs.contains(deposit.id))
        }
        let fullPrice = matchFullPriceRepayments(
            deposits: fullPriceDeposits,
            matchedPairs: matchedPairs,
            settleWindow: parameters.settleWindow
        )
        shortlisted.blocks.removeAll { fullPrice.usedIDs.contains($0.depositID) }
        let claimed = shortlisted.claimedIDs.union(fullPrice.usedIDs)

        let availableForRepayment = existing.remainingUp.filter { !claimed.contains($0.id) }
        let repaymentProgress = passProgress(.repayments, number: 5, reporter: progress)
        let repaid: ZeroNetResult
        if parameters.sharedAccount {
            repaid = .init(matches: [], remaining: availableForRepayment)
            repaymentProgress(0, 0)
        } else {
            repaid = try matchZeroNet(
                up: availableForRepayment,
                window: parameters.reimbursementWindow,
                requireSameMerchant: false,
                partners: parameters.partners,
                checkCancellation: checkCancellation,
                progress: repaymentProgress
            )
        }
        // Pass 4r: a partner repaid in full a bill YNAB already holds at the
        // full price. It runs after pass 5 so an unentered bill of the same
        // amount keeps priority; the YNAB row should go to 0.00.
        let fullRepaidDeposits = parameters.sharedAccount ? [] : repaid.remaining.filter { deposit in
            let decision = parameters.splitDecisions[deposit.id]
            return deposit.money.cents > 0
                && isPartner(deposit, partners: parameters.partners)
                && deposit.transactionType != "Refund"
                && (decision == nil || decision == .automatic)
                && (openBlockIDs.contains(deposit.id) || !blockIDs.contains(deposit.id))
        }
        let fullRepaid = matchFullyRepaidEntries(
            deposits: fullRepaidDeposits,
            matchedPairs: matchedPairs.filter { !fullPrice.usedIDs.contains($0.0.id) },
            window: parameters.reimbursementWindow
        )
        shortlisted.blocks.removeAll { fullRepaid.usedIDs.contains($0.depositID) }

        let amended = try matchCorrections(
            up: repaid.remaining.filter { !fullRepaid.usedIDs.contains($0.id) } + saverMoves + transfers.heldUp,
            ynab: existing.remainingYNAB + transfers.heldYNAB,
            transferLinks: parameters.transferLinks,
            days: parameters.amendDays,
            centsTolerance: parameters.amendToleranceCents,
            checkCancellation: checkCancellation,
            progress: passProgress(.corrections, number: 6, reporter: progress)
        )
        let corrections = held.matches + fullPrice.matches + fullRepaid.matches + amended.matches

        let blockDepositIDs = Set(shortlisted.blocks.map(\.depositID))
        let adds = amended.remainingUp
            .filter { !blockDepositIDs.contains($0.id) }
            .map {
                AddAction(
                    upID: $0.id,
                    cents: $0.money.cents,
                    date: $0.date,
                    status: $0.status,
                    cleared: $0.status == "HELD" ? parameters.heldStatus : "cleared",
                    transferYNABAccountID: $0.transferAccountID.flatMap { parameters.transferLinks[$0] }
                )
            }
            .sorted { $0.upID < $1.upID }
        let queries = amended.remainingYNAB
            .map { QueryAction(ynabID: $0.id, cents: $0.money.cents, date: $0.date) }
            .sorted { $0.ynabID < $1.ynabID }

        let upTotal = up.reduce(0) { $0 + $1.money.cents }
        let ynabTotal = filteredYNAB.reduce(0) { $0 + $1.money.cents }
        let shareTotal = shortlisted.blocks.reduce(0) { total, block in
            total + (block.yourShareCents ?? 0)
        }
        let unassignedTotal = shortlisted.blocks.reduce(0) { total, block in
            total + (block.chosenPurchaseID == nil ? block.depositCents : 0)
        }
        let totals = ReconciliationTotals(
            upTotalCents: upTotal,
            ynabTotalCents: ynabTotal,
            gapCents: upTotal - ynabTotal,
            addTotalCents: adds.reduce(0) { $0 + $1.cents },
            shareTotalCents: shareTotal,
            unassignedRepaymentTotalCents: unassignedTotal,
            amendTotalCents: corrections.reduce(0) { $0 + $1.deltaCents },
            queryTotalCents: queries.reduce(0) { $0 - $1.cents }
        )

        return Reconciliation(
            matched: (transfers.matches + named + direct.matches).sorted { $0.upID < $1.upID },
            reversals: reversals.matches.sorted { $0.purchaseID < $1.purchaseID },
            splitsInYNAB: (namedSplits + existing.matches).sorted { $0.ynabID < $1.ynabID },
            repaid: repaid.matches.sorted { $0.purchaseID < $1.purchaseID },
            shareBlocks: shortlisted.blocks.sorted { $0.depositID < $1.depositID },
            amends: corrections.sorted { $0.upID < $1.upID },
            adds: adds,
            queries: queries,
            totals: totals,
            inputCounts: .init(up: up.count, ynab: filteredYNAB.count),
            warnings: warnings
        )
    }

    private func passProgress(
        _ pass: ReconciliationProgress.Pass,
        number: Int,
        reporter: @escaping @Sendable (ReconciliationProgress) -> Void
    ) -> @Sendable (Int, Int) -> Void {
        { completed, total in
            reporter(ReconciliationProgress(
                pass: pass,
                passNumber: number,
                passCount: 6,
                completedUnits: completed,
                totalUnits: total
            ))
        }
    }
}

private extension Reconciler {
    struct DirectResult {
        let matches: [DirectMatch]
        let remainingUp: [UpTransaction]
        let remainingYNAB: [YNABTransaction]
    }

    struct TransferResult {
        let matches: [DirectMatch]
        /// Unmatched moves to or from a linked Saver, and unmatched YNAB
        /// transfers to a linked account. Only pass 6 sees these.
        let heldUp: [UpTransaction]
        let heldYNAB: [YNABTransaction]
        let ordinaryUp: [UpTransaction]
        let ordinaryYNAB: [YNABTransaction]
    }

    /// Pass 1t: same signed amount, within `tolerance` days, and the YNAB row
    /// is a transfer to the account the Up Saver is linked to. One-to-one,
    /// ranked by date gap, sent by the app, Up date, Up id, YNAB id.
    func matchTransfers(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        links: [String: String],
        tolerance: Int,
        sentIDs: Set<String>,
        checkCancellation: () throws -> Void
    ) throws -> TransferResult {
        guard !links.isEmpty else {
            return .init(matches: [], heldUp: [], heldYNAB: [], ordinaryUp: up, ordinaryYNAB: ynab)
        }
        let linkedAccounts = Set(links.values)
        let moves = up.filter { linkedAccount($0, links: links) != nil }
        let rows = ynab.filter { $0.transferAccountID.map(linkedAccounts.contains) ?? false }
        let moveIDs = Set(moves.map(\.id))
        let rowIDs = Set(rows.map(\.id))
        var candidates: [DirectCandidate] = []
        for move in moves {
            try checkCancellation()
            let account = linkedAccount(move, links: links)
            for row in rows where row.transferAccountID == account && row.money == move.money {
                let gap = abs(move.date.days(to: row.date))
                guard gap <= tolerance else { continue }
                candidates.append(.init(gap: gap, up: move, ynab: row))
            }
        }
        candidates.sort {
            if $0.gap != $1.gap { return $0.gap < $1.gap }
            let sent = (sentIDs.contains($0.up.id), sentIDs.contains($1.up.id))
            if sent.0 != sent.1 { return sent.0 }
            if $0.up.date != $1.up.date { return $0.up.date < $1.up.date }
            if $0.up.id != $1.up.id { return $0.up.id < $1.up.id }
            return $0.ynab.id < $1.ynab.id
        }
        var usedUp: Set<String> = []
        var usedYNAB: Set<String> = []
        var matches: [DirectMatch] = []
        for candidate in candidates {
            guard !usedUp.contains(candidate.up.id), !usedYNAB.contains(candidate.ynab.id) else { continue }
            usedUp.insert(candidate.up.id)
            usedYNAB.insert(candidate.ynab.id)
            matches.append(candidate.match)
        }
        return .init(
            matches: matches,
            heldUp: moves.filter { !usedUp.contains($0.id) },
            heldYNAB: rows.filter { !usedYNAB.contains($0.id) },
            ordinaryUp: up.filter { !moveIDs.contains($0.id) },
            ordinaryYNAB: ynab.filter { !rowIDs.contains($0.id) }
        )
    }

    /// The YNAB account a move goes to or comes from, when its Saver is linked.
    func linkedAccount(_ transaction: UpTransaction, links: [String: String]) -> String? {
        transaction.transferAccountID.flatMap { links[$0] }
    }

    func isSaverMove(_ transaction: UpTransaction, savers: Set<String>) -> Bool {
        transaction.transferAccountID.map(savers.contains) ?? false
    }

    struct DirectCandidate {
        let gap: Int
        let up: UpTransaction
        let ynab: YNABTransaction

        var match: DirectMatch {
            .init(upID: up.id, ynabID: ynab.id, cents: up.money.cents, dayGap: gap)
        }
    }

    func matchDirect(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        tolerance: Int,
        requireAlikeNames: Bool,
        sentIDs: Set<String>,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> DirectResult {
        let candidates = try directCandidates(
            up: up,
            ynab: ynab,
            tolerance: tolerance,
            requireAlikeNames: requireAlikeNames,
            sentIDs: sentIDs,
            checkCancellation: checkCancellation,
            progress: progress
        )
        var usedUp: Set<String> = []
        var usedYNAB: Set<String> = []
        var matches: [DirectMatch] = []
        for candidate in candidates {
            guard !usedUp.contains(candidate.up.id), !usedYNAB.contains(candidate.ynab.id) else { continue }
            usedUp.insert(candidate.up.id)
            usedYNAB.insert(candidate.ynab.id)
            matches.append(candidate.match)
        }
        return DirectResult(
            matches: matches,
            remainingUp: up.filter { !usedUp.contains($0.id) },
            remainingYNAB: ynab.filter { !usedYNAB.contains($0.id) }
        )
    }

    /// Every pass 1 pair (same signed amount, within `tolerance` days),
    /// sorted by date gap, sent by the app, Up date, Up id.
    func directCandidates(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        tolerance: Int,
        requireAlikeNames: Bool,
        sentIDs: Set<String>,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> [DirectCandidate] {
        let ynabByAmount = Dictionary(grouping: ynab, by: { $0.money.cents })
        var candidates: [DirectCandidate] = []
        progress(0, up.count)
        for (bankIndex, bank) in up.enumerated() {
            try checkCancellation()
            for (budgetIndex, budget) in (ynabByAmount[bank.money.cents] ?? []).enumerated() {
                if budgetIndex.isMultiple(of: 256) { try checkCancellation() }
                let gap = abs(bank.date.days(to: budget.date))
                guard gap <= tolerance else { continue }
                if requireAlikeNames, !PayeeNames.alike(bank.description, budget.payeeName) { continue }
                candidates.append(.init(gap: gap, up: bank, ynab: budget))
            }
            reportProgress(bankIndex + 1, total: up.count, progress: progress)
        }
        candidates.sort {
            if $0.gap != $1.gap { return $0.gap < $1.gap }
            let sent = (sentIDs.contains($0.up.id), sentIDs.contains($1.up.id))
            if sent.0 != sent.1 { return sent.0 }
            if $0.up.date != $1.up.date { return $0.up.date < $1.up.date }
            return $0.up.id < $1.up.id
        }
        return candidates
    }

    struct NamedFirstResult {
        let direct: [DirectMatch]
        let splits: [ExistingSplit]
        let remainingUp: [UpTransaction]
        let remainingYNAB: [YNABTransaction]
    }

    /// Pass 1a+1s+1p: direct matches and shared costs already in YNAB whose
    /// names agree, and payments to a partner, claimed together one-to-one
    /// across every Up and YNAB id. Ranked by date gap (1a, 1p: Up to YNAB;
    /// 1s: purchase to YNAB), then 1a, 1s, 1p, then each kind's own
    /// tie-breaks. A same-merchant bill a week away must not take a YNAB row
    /// that a same-day split or a same-day payment to a partner explains.
    func matchNamedDirectAndSplits(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        tolerance: Int,
        reimbursementWindow: Int,
        partners: [String],
        sharedAccount: Bool,
        unlinkedSavers: Set<String>,
        sentIDs: Set<String>,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> NamedFirstResult {
        let pairs = try directCandidates(
            up: up,
            ynab: ynab,
            tolerance: tolerance,
            requireAlikeNames: true,
            sentIDs: sentIDs,
            checkCancellation: checkCancellation,
            progress: progress
        )
        let triples = sharedAccount ? [] : try existingSplitCandidates(
            up: up.filter { !isSaverMove($0, savers: unlinkedSavers) },
            ynab: ynab,
            tolerance: tolerance,
            reimbursementWindow: reimbursementWindow,
            requireAlikeNames: true,
            checkCancellation: checkCancellation,
            progress: progress
        )
        // Pass 1p: the payee of a payment to a partner is the shop it was
        // for, so its name can never agree. An empty partner list means "every
        // inflow may be a repayment"; it does not make every outflow a payment
        // to a partner.
        let partnerPairs = sharedAccount || partners.isEmpty ? [] : try directCandidates(
            up: up.filter { $0.money.cents < 0 && isPartner($0, partners: partners) },
            ynab: ynab,
            tolerance: tolerance,
            requireAlikeNames: false,
            sentIDs: sentIDs,
            checkCancellation: checkCancellation,
            progress: { _, _ in }
        )
        // Each list is already in its own tie-break order; `rank` keeps that
        // order within a kind and gap.
        enum Kind { case pair(DirectCandidate), triple(ExistingCandidate), partner(DirectCandidate) }
        struct Ranked { let gap: Int; let kindOrder: Int; let rank: Int; let kind: Kind }
        var ranked = pairs.enumerated().map { Ranked(gap: $1.gap, kindOrder: 0, rank: $0, kind: .pair($1)) }
            + triples.enumerated().map { Ranked(gap: $1.dateGap, kindOrder: 1, rank: $0, kind: .triple($1)) }
            + partnerPairs.enumerated().map { Ranked(gap: $1.gap, kindOrder: 2, rank: $0, kind: .partner($1)) }
        ranked.sort {
            if $0.gap != $1.gap { return $0.gap < $1.gap }
            if $0.kindOrder != $1.kindOrder { return $0.kindOrder < $1.kindOrder }
            return $0.rank < $1.rank
        }

        var usedUp: Set<String> = []
        var usedYNAB: Set<String> = []
        var direct: [DirectMatch] = []
        var splits: [ExistingSplit] = []
        for candidate in ranked {
            try checkCancellation()
            switch candidate.kind {
            case .pair(let pair):
                guard !usedUp.contains(pair.up.id), !usedYNAB.contains(pair.ynab.id) else { continue }
                usedUp.insert(pair.up.id)
                usedYNAB.insert(pair.ynab.id)
                direct.append(pair.match)
            case .triple(let triple):
                guard !usedYNAB.contains(triple.ynab.id),
                      !usedUp.contains(triple.purchase.id),
                      !usedUp.contains(triple.deposit.id) else { continue }
                usedYNAB.insert(triple.ynab.id)
                usedUp.insert(triple.purchase.id)
                usedUp.insert(triple.deposit.id)
                splits.append(triple.split)
            case .partner(let pair):
                guard !usedUp.contains(pair.up.id), !usedYNAB.contains(pair.ynab.id) else { continue }
                // Being a partner is weaker evidence than a name. Leave the
                // row to 1h and 1b when something else explains it as closely.
                let hasRival = up.contains { other in
                    !usedUp.contains(other.id)
                        && !isPartner(other, partners: partners)
                        && (other.money.cents == pair.ynab.money.cents
                            || (other.status != "HELD" && other.heldCents == pair.ynab.money.cents))
                        && abs(other.date.days(to: pair.ynab.date)) <= pair.gap
                }
                guard !hasRival else { continue }
                usedUp.insert(pair.up.id)
                usedYNAB.insert(pair.ynab.id)
                direct.append(pair.match)
            }
        }
        return NamedFirstResult(
            direct: direct,
            splits: splits,
            remainingUp: up.filter { !usedUp.contains($0.id) },
            remainingYNAB: ynab.filter { !usedYNAB.contains($0.id) }
        )
    }

    struct ZeroNetResult {
        let matches: [ZeroNetPair]
        let remaining: [UpTransaction]
    }

    struct ZeroNetCandidate {
        let gap: Int
        let purchase: UpTransaction
        let credit: UpTransaction
    }

    func matchZeroNet(
        up: [UpTransaction],
        window: Int,
        requireSameMerchant: Bool,
        partners: [String]?,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> ZeroNetResult {
        let purchases = up.filter { $0.money.cents < 0 }
        // Pass 5 passes the partner list: only someone you split costs with
        // can repay a bill in full. A Saver transfer or a stranger's payment
        // that happens to equal a purchase must not cancel it.
        let credits = up.filter { credit in
            credit.money.cents > 0 && (partners.map { isPartner(credit, partners: $0) } ?? true)
        }
        let creditsByAmount = Dictionary(grouping: credits, by: { $0.money.cents })
        var candidates: [ZeroNetCandidate] = []
        progress(0, purchases.count)
        for (purchaseIndex, purchase) in purchases.enumerated() {
            try checkCancellation()
            for (creditIndex, credit) in (creditsByAmount[-purchase.money.cents] ?? []).enumerated() {
                if creditIndex.isMultiple(of: 256) { try checkCancellation() }
                let gap = abs(purchase.date.days(to: credit.date))
                guard gap <= window else { continue }
                if requireSameMerchant,
                   purchase.description.caseInsensitiveCompare(credit.description) != .orderedSame {
                    continue
                }
                if purchase.categoryID != nil, credit.categoryID != nil,
                   !sameCategory(purchase, credit) {
                    continue
                }
                candidates.append(.init(gap: gap, purchase: purchase, credit: credit))
            }
            reportProgress(purchaseIndex + 1, total: purchases.count, progress: progress)
        }
        candidates.sort {
            if $0.gap != $1.gap { return $0.gap < $1.gap }
            if $0.purchase.id != $1.purchase.id { return $0.purchase.id < $1.purchase.id }
            return $0.credit.id < $1.credit.id
        }
        var used: Set<String> = []
        var matches: [ZeroNetPair] = []
        for candidate in candidates {
            guard !used.contains(candidate.purchase.id), !used.contains(candidate.credit.id) else { continue }
            used.insert(candidate.purchase.id)
            used.insert(candidate.credit.id)
            matches.append(.init(
                purchaseID: candidate.purchase.id,
                creditID: candidate.credit.id,
                cents: candidate.purchase.money.cents
            ))
        }
        return .init(matches: matches, remaining: up.filter { !used.contains($0.id) })
    }

    struct ExistingResult {
        let matches: [ExistingSplit]
        let remainingUp: [UpTransaction]
        let remainingYNAB: [YNABTransaction]
    }

    struct ExistingCandidate {
        let dateGap: Int
        let doubledEvenness: Int
        let ynab: YNABTransaction
        let purchase: UpTransaction
        let deposit: UpTransaction

        var split: ExistingSplit {
            .init(
                ynabID: ynab.id,
                purchaseID: purchase.id,
                depositID: deposit.id,
                yourShareCents: ynab.money.cents
            )
        }
    }

    func matchExistingSplits(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        tolerance: Int,
        reimbursementWindow: Int,
        requireAlikeNames: Bool,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> ExistingResult {
        let candidates = try existingSplitCandidates(
            up: up,
            ynab: ynab,
            tolerance: tolerance,
            reimbursementWindow: reimbursementWindow,
            requireAlikeNames: requireAlikeNames,
            checkCancellation: checkCancellation,
            progress: progress
        )
        var usedUp: Set<String> = []
        var usedYNAB: Set<String> = []
        var matches: [ExistingSplit] = []
        for candidate in candidates {
            guard !usedYNAB.contains(candidate.ynab.id),
                  !usedUp.contains(candidate.purchase.id),
                  !usedUp.contains(candidate.deposit.id) else { continue }
            usedYNAB.insert(candidate.ynab.id)
            usedUp.insert(candidate.purchase.id)
            usedUp.insert(candidate.deposit.id)
            matches.append(candidate.split)
        }
        return .init(
            matches: matches,
            remainingUp: up.filter { !usedUp.contains($0.id) },
            remainingYNAB: ynab.filter { !usedYNAB.contains($0.id) }
        )
    }

    /// Every purchase + deposit pair that adds up to a negative YNAB row,
    /// sorted by date gap, evenness, YNAB id, purchase id, deposit id.
    func existingSplitCandidates(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        tolerance: Int,
        reimbursementWindow: Int,
        requireAlikeNames: Bool,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> [ExistingCandidate] {
        let purchases = up.filter { $0.money.cents < 0 }
        let deposits = up.filter { $0.money.cents > 0 }
        let purchasesByDay = Dictionary(grouping: purchases, by: { $0.date.dayOrdinal })
        let depositsByAmountAndDay = Dictionary(grouping: deposits, by: { $0.money.cents }).mapValues {
            Dictionary(grouping: $0, by: { $0.date.dayOrdinal })
        }
        var candidates: [ExistingCandidate] = []
        let negativeYNAB = ynab.filter { $0.money.cents < 0 }
        progress(0, negativeYNAB.count)
        for (budgetIndex, budget) in negativeYNAB.enumerated() {
            try checkCancellation()
            let budgetDay = budget.date.dayOrdinal
            for purchaseDay in (budgetDay - tolerance)...(budgetDay + tolerance) {
                for purchase in purchasesByDay[purchaseDay] ?? [] where purchase.money.cents < budget.money.cents {
                    try checkCancellation()
                    if requireAlikeNames, !PayeeNames.alike(purchase.description, budget.payeeName) { continue }
                    let dateGap = abs(purchaseDay - budgetDay)
                    let requiredDeposit = budget.money.cents - purchase.money.cents
                    guard let depositsByDay = depositsByAmountAndDay[requiredDeposit] else { continue }
                    for depositDay in (purchaseDay - reimbursementWindow)...(purchaseDay + reimbursementWindow) {
                        for deposit in depositsByDay[depositDay] ?? [] {
                            let evenness = abs(2 * deposit.money.cents - abs(purchase.money.cents))
                            candidates.append(.init(
                                dateGap: dateGap,
                                doubledEvenness: evenness,
                                ynab: budget,
                                purchase: purchase,
                                deposit: deposit
                            ))
                        }
                    }
                }
            }
            reportProgress(budgetIndex + 1, total: negativeYNAB.count, progress: progress)
        }
        candidates.sort {
            if $0.dateGap != $1.dateGap { return $0.dateGap < $1.dateGap }
            if $0.doubledEvenness != $1.doubledEvenness { return $0.doubledEvenness < $1.doubledEvenness }
            if $0.ynab.id != $1.ynab.id { return $0.ynab.id < $1.ynab.id }
            if $0.purchase.id != $1.purchase.id { return $0.purchase.id < $1.purchase.id }
            return $0.deposit.id < $1.deposit.id
        }
        return candidates
    }

    struct ShortlistResult {
        var blocks: [ShareBlock]
        let claimedIDs: Set<String>
    }

    struct RatedCandidate {
        let purchase: UpTransaction
        let score: Int
        let band: Int?
        let share: Int
        let reasons: [String]
    }

    struct WorkingBlock {
        let deposit: UpTransaction
        var candidates: [RatedCandidate]
        var contenderIndexes: [Int]
        var chosenIndex: Int?
        var tied: Bool
    }

    func buildShareBlocks(
        up: [UpTransaction],
        parameters: ReconciliationParameters,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> ShortlistResult {
        let purchases = up.filter { $0.money.cents < 0 }
        let deposits = up.filter {
            $0.money.cents > 0
                && isPartner($0, partners: parameters.partners)
                && $0.transactionType != "Refund"
        }.sorted {
            if $0.date != $1.date { return $0.date < $1.date }
            return $0.money.cents > $1.money.cents
        }
        var working: [WorkingBlock] = []
        progress(0, deposits.count)
        for (depositIndex, deposit) in deposits.enumerated() {
            defer {
                reportProgress(depositIndex + 1, total: deposits.count, progress: progress)
            }
            try checkCancellation()
            if parameters.splitDecisions[deposit.id] == .notASplit {
                continue
            }
            var candidates: [RatedCandidate] = []
            for (purchaseIndex, purchase) in purchases.enumerated() {
                if purchaseIndex.isMultiple(of: 256) { try checkCancellation() }
                let offset = purchase.date.days(to: deposit.date)
                guard offset >= -2, offset <= parameters.settleWindow else { continue }
                guard purchase.description.caseInsensitiveCompare(deposit.description) != .orderedSame else { continue }
                guard purchase.money.cents + deposit.money.cents < 0 else { continue }
                guard let score = SplitScorer.score(
                    purchase: purchase,
                    deposit: deposit,
                    settleWindow: parameters.settleWindow
                ), score.score >= parameters.scoreFloor else { continue }
                candidates.append(.init(
                    purchase: purchase,
                    score: score.score,
                    band: score.band,
                    share: score.yourShareCents,
                    reasons: score.reasons
                ))
            }
            candidates.sort {
                if $0.score != $1.score { return $0.score > $1.score }
                if $0.purchase.date != $1.purchase.date { return $0.purchase.date < $1.purchase.date }
                return $0.purchase.id < $1.purchase.id
            }
            candidates = Array(candidates.prefix(parameters.shortlistSize))
            guard !candidates.isEmpty else { continue }
            let bestBand = candidates.compactMap(\.band).min()
            let contenders = bestBand.map { band in
                candidates.indices.filter { candidates[$0].band == band }
            } ?? []
            working.append(.init(
                deposit: deposit,
                candidates: candidates,
                contenderIndexes: contenders,
                chosenIndex: nil,
                tied: contenders.count > 1
            ))
        }

        var takenPurchases: Set<String> = []

        // Explicit user choices outrank automatic evidence claims. The UI only
        // offers candidates from the shortlist, so an unavailable id remains
        // unselected instead of inventing a pairing.
        let explicit = working.indices.compactMap { blockIndex -> (Int, Int)? in
            guard case .purchase(let purchaseID) = parameters.splitDecisions[working[blockIndex].deposit.id],
                  let candidateIndex = working[blockIndex].candidates.firstIndex(where: { $0.purchase.id == purchaseID }) else {
                return nil
            }
            return (blockIndex, candidateIndex)
        }.sorted { working[$0.0].deposit.id < working[$1.0].deposit.id }
        for (blockIndex, candidateIndex) in explicit {
            let purchaseID = working[blockIndex].candidates[candidateIndex].purchase.id
            guard takenPurchases.insert(purchaseID).inserted else { continue }
            working[blockIndex].chosenIndex = candidateIndex
        }

        let eligible = working.indices.filter {
            parameters.splitDecisions[working[$0].deposit.id] == nil
                || parameters.splitDecisions[working[$0].deposit.id] == .automatic
        }.filter { working[$0].contenderIndexes.count == 1 }.sorted {
            let lhs = working[$0].candidates[working[$0].contenderIndexes[0]]
            let rhs = working[$1].candidates[working[$1].contenderIndexes[0]]
            if lhs.band != rhs.band { return lhs.band! < rhs.band! }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return working[$0].deposit.id < working[$1].deposit.id
        }
        for blockIndex in eligible {
            let candidateIndex = working[blockIndex].contenderIndexes[0]
            let purchaseID = working[blockIndex].candidates[candidateIndex].purchase.id
            guard !takenPurchases.contains(purchaseID) else { continue }
            working[blockIndex].chosenIndex = candidateIndex
            takenPurchases.insert(purchaseID)
        }

        var claimed = takenPurchases
        var blocks: [ShareBlock] = []
        for block in working {
            let chosen = block.chosenIndex.map { block.candidates[$0] }
            // Every listed repayment belongs to this pass, including tied or
            // otherwise unresolved blocks. Its purchase remains available
            // until selected, but pass 5 must not consume the repayment again.
            claimed.insert(block.deposit.id)
            let rendered = block.candidates.indices.map { index in
                let candidate = block.candidates[index]
                return ShareCandidate(
                    purchaseID: candidate.purchase.id,
                    purchaseCents: candidate.purchase.money.cents,
                    score: candidate.score,
                    band: candidate.band,
                    jointBest: block.tied && block.contenderIndexes.contains(index),
                    yourShareCents: candidate.share,
                    reasons: candidate.reasons
                )
            }
            blocks.append(.init(
                depositID: block.deposit.id,
                depositCents: block.deposit.money.cents,
                chosenPurchaseID: chosen?.purchase.id,
                yourShareCents: chosen.map { -$0.share },
                tied: block.tied,
                candidates: rendered
            ))
        }
        return .init(blocks: blocks, claimedIDs: claimed)
    }

    struct CorrectionResult {
        let matches: [AmountCorrection]
        let remainingUp: [UpTransaction]
        let remainingYNAB: [YNABTransaction]
    }

    struct CorrectionCandidate {
        let magnitude: Int
        let dateGap: Int
        let ynab: YNABTransaction
        let up: UpTransaction
    }

    func matchCorrections(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        transferLinks: [String: String],
        days: Int,
        centsTolerance: Int,
        checkCancellation: () throws -> Void,
        progress: (Int, Int) -> Void
    ) throws -> CorrectionResult {
        let upByAmount = Dictionary(grouping: up, by: { $0.money.cents })
        let linkedAccounts = Set(transferLinks.values)
        var candidates: [CorrectionCandidate] = []
        progress(0, ynab.count)
        for (budgetIndex, budget) in ynab.enumerated() {
            try checkCancellation()
            // A transfer is only a typo of a move to the same account, and an
            // ordinary entry only of an ordinary transaction.
            let budgetAccount = budget.transferAccountID.flatMap { linkedAccounts.contains($0) ? $0 : nil }
            let lower = budget.money.cents - centsTolerance
            let upper = budget.money.cents + centsTolerance
            for amount in lower...upper where amount != budget.money.cents {
                if (amount - lower).isMultiple(of: 128) { try checkCancellation() }
                for bank in upByAmount[amount] ?? [] {
                    guard (budget.money.cents < 0) == (bank.money.cents < 0) else { continue }
                    guard linkedAccount(bank, links: transferLinks) == budgetAccount else { continue }
                let difference = abs(bank.money.cents - budget.money.cents)
                let gap = abs(bank.date.days(to: budget.date))
                guard difference > 0, difference <= centsTolerance, gap <= days else { continue }
                candidates.append(.init(magnitude: difference, dateGap: gap, ynab: budget, up: bank))
                }
            }
            reportProgress(budgetIndex + 1, total: ynab.count, progress: progress)
        }
        candidates.sort {
            if $0.magnitude != $1.magnitude { return $0.magnitude < $1.magnitude }
            if $0.dateGap != $1.dateGap { return $0.dateGap < $1.dateGap }
            if $0.ynab.id != $1.ynab.id { return $0.ynab.id < $1.ynab.id }
            return $0.up.id < $1.up.id
        }
        var usedUp: Set<String> = []
        var usedYNAB: Set<String> = []
        var matches: [AmountCorrection] = []
        for candidate in candidates {
            guard !usedUp.contains(candidate.up.id), !usedYNAB.contains(candidate.ynab.id) else { continue }
            usedUp.insert(candidate.up.id)
            usedYNAB.insert(candidate.ynab.id)
            matches.append(.init(
                ynabID: candidate.ynab.id,
                upID: candidate.up.id,
                ynabCents: candidate.ynab.money.cents,
                upCents: candidate.up.money.cents,
                deltaCents: candidate.up.money.cents - candidate.ynab.money.cents
            ))
        }
        return .init(
            matches: matches,
            remainingUp: up.filter { !usedUp.contains($0.id) },
            remainingYNAB: ynab.filter { !usedYNAB.contains($0.id) }
        )
    }

    /// A settled Up transaction whose original held amount equals a YNAB row:
    /// the row was entered while pending and the charge then changed. Exact,
    /// so it applies whatever the size of the difference.
    func matchHeldAmounts(
        up: [UpTransaction],
        ynab: [YNABTransaction],
        tolerance: Int,
        checkCancellation: () throws -> Void
    ) throws -> CorrectionResult {
        let ynabByAmount = Dictionary(grouping: ynab, by: { $0.money.cents })
        var candidates: [CorrectionCandidate] = []
        for bank in up {
            try checkCancellation()
            guard bank.status != "HELD",
                  let heldCents = bank.heldCents,
                  heldCents != bank.money.cents else { continue }
            for budget in ynabByAmount[heldCents] ?? [] {
                let gap = abs(bank.date.days(to: budget.date))
                guard gap <= tolerance else { continue }
                candidates.append(.init(magnitude: 0, dateGap: gap, ynab: budget, up: bank))
            }
        }
        candidates.sort {
            if $0.dateGap != $1.dateGap { return $0.dateGap < $1.dateGap }
            if $0.ynab.id != $1.ynab.id { return $0.ynab.id < $1.ynab.id }
            return $0.up.id < $1.up.id
        }
        var usedUp: Set<String> = []
        var usedYNAB: Set<String> = []
        var matches: [AmountCorrection] = []
        for candidate in candidates {
            guard !usedUp.contains(candidate.up.id), !usedYNAB.contains(candidate.ynab.id) else { continue }
            usedUp.insert(candidate.up.id)
            usedYNAB.insert(candidate.ynab.id)
            matches.append(.init(
                ynabID: candidate.ynab.id,
                upID: candidate.up.id,
                ynabCents: candidate.ynab.money.cents,
                upCents: candidate.up.money.cents,
                deltaCents: candidate.up.money.cents - candidate.ynab.money.cents
            ))
        }
        return .init(
            matches: matches,
            remainingUp: up.filter { !usedUp.contains($0.id) },
            remainingYNAB: ynab.filter { !usedYNAB.contains($0.id) }
        )
    }

    struct FullPriceResult {
        let matches: [AmountCorrection]
        let usedIDs: Set<String>
    }

    /// A partner repayment that is exactly half of a bill YNAB already holds
    /// at the full price: the YNAB row should be corrected to your half.
    func matchFullPriceRepayments(
        deposits: [UpTransaction],
        matchedPairs: [(UpTransaction, YNABTransaction)],
        settleWindow: Int
    ) -> FullPriceResult {
        struct Candidate {
            let offset: Int
            let purchase: UpTransaction
            let budget: YNABTransaction
            let deposit: UpTransaction
        }
        var candidates: [Candidate] = []
        for deposit in deposits {
            for (purchase, budget) in matchedPairs where purchase.money.cents < 0 {
                let offset = purchase.date.days(to: deposit.date)
                guard offset >= -2, offset <= settleWindow else { continue }
                guard purchase.description.caseInsensitiveCompare(deposit.description) != .orderedSame else { continue }
                guard abs(abs(purchase.money.cents) - 2 * deposit.money.cents) <= 1 else { continue }
                candidates.append(.init(offset: abs(offset), purchase: purchase, budget: budget, deposit: deposit))
            }
        }
        candidates.sort {
            if $0.offset != $1.offset { return $0.offset < $1.offset }
            if $0.purchase.date != $1.purchase.date { return $0.purchase.date < $1.purchase.date }
            if $0.purchase.id != $1.purchase.id { return $0.purchase.id < $1.purchase.id }
            return $0.deposit.id < $1.deposit.id
        }
        var used: Set<String> = []
        var matches: [AmountCorrection] = []
        for candidate in candidates {
            guard !used.contains(candidate.purchase.id), !used.contains(candidate.deposit.id) else { continue }
            used.insert(candidate.purchase.id)
            used.insert(candidate.deposit.id)
            matches.append(.init(
                ynabID: candidate.budget.id,
                upID: candidate.purchase.id,
                ynabCents: candidate.budget.money.cents,
                upCents: candidate.purchase.money.cents + candidate.deposit.money.cents,
                deltaCents: candidate.deposit.money.cents,
                repaymentID: candidate.deposit.id
            ))
        }
        return .init(matches: matches, usedIDs: used)
    }

    /// A partner repayment equal to the whole of a bill YNAB already holds at
    /// the full price: the YNAB row should be corrected to 0.00.
    func matchFullyRepaidEntries(
        deposits: [UpTransaction],
        matchedPairs: [(UpTransaction, YNABTransaction)],
        window: Int
    ) -> FullPriceResult {
        struct Candidate {
            let gap: Int
            let purchase: UpTransaction
            let budget: YNABTransaction
            let deposit: UpTransaction
        }
        var candidates: [Candidate] = []
        for deposit in deposits {
            for (purchase, budget) in matchedPairs where purchase.money.cents < 0 {
                guard deposit.money.cents == -purchase.money.cents else { continue }
                let gap = abs(purchase.date.days(to: deposit.date))
                guard gap <= window else { continue }
                guard purchase.description.caseInsensitiveCompare(deposit.description) != .orderedSame else { continue }
                if purchase.categoryID != nil, deposit.categoryID != nil,
                   !sameCategory(purchase, deposit) {
                    continue
                }
                candidates.append(.init(gap: gap, purchase: purchase, budget: budget, deposit: deposit))
            }
        }
        candidates.sort {
            if $0.gap != $1.gap { return $0.gap < $1.gap }
            if $0.purchase.id != $1.purchase.id { return $0.purchase.id < $1.purchase.id }
            return $0.deposit.id < $1.deposit.id
        }
        var used: Set<String> = []
        var matches: [AmountCorrection] = []
        for candidate in candidates {
            guard !used.contains(candidate.purchase.id), !used.contains(candidate.deposit.id) else { continue }
            used.insert(candidate.purchase.id)
            used.insert(candidate.deposit.id)
            matches.append(.init(
                ynabID: candidate.budget.id,
                upID: candidate.purchase.id,
                ynabCents: candidate.budget.money.cents,
                upCents: 0,
                deltaCents: candidate.deposit.money.cents,
                repaymentID: candidate.deposit.id
            ))
        }
        return .init(matches: matches, usedIDs: used)
    }

    func sameCategory(_ lhs: UpTransaction, _ rhs: UpTransaction) -> Bool {
        lhs.categoryID != nil
            && lhs.categoryID == rhs.categoryID
            && lhs.parentCategoryID == rhs.parentCategoryID
    }

    func isPartner(_ transaction: UpTransaction, partners: [String]) -> Bool {
        guard !partners.isEmpty else { return true }
        return partners
            .filter { !$0.isEmpty }
            .contains { transaction.description.localizedCaseInsensitiveContains($0) }
    }

    func reportProgress(_ completed: Int, total: Int, progress: (Int, Int) -> Void) {
        let reportingInterval = max(1, total / 100)
        if completed == total || completed == 1 || completed.isMultiple(of: reportingInterval) {
            progress(completed, total)
        }
    }
}

public enum SplitScorer {
    public struct Score: Equatable, Sendable {
        public let score: Int
        public let band: Int?
        public let yourShareCents: Int
        public let reasons: [String]
    }

    public static func score(
        purchase: UpTransaction,
        deposit: UpTransaction,
        settleWindow: Int
    ) -> Score? {
        let total = abs(purchase.money.cents)
        let theirs = deposit.money.cents
        let yours = total - theirs
        guard yours > 0 else { return nil }
        let sameCategory = purchase.categoryID != nil
            && purchase.categoryID == deposit.categoryID
            && purchase.parentCategoryID == deposit.parentCategoryID
        let sameCategoryID = purchase.categoryID != nil && purchase.categoryID == deposit.categoryID
        let offset = purchase.date.days(to: deposit.date)
        let nonnegativeOffset = max(offset, 0)

        if abs(total - 2 * theirs) <= 1 {
            var reasons = ["exactly half"]
            var points = 90 + proximityPoints(maximum: 4, offset: nonnegativeOffset, window: settleWindow)
            if sameCategory {
                points += 6
                reasons.append("same category")
            }
            return Score(
                score: min(points, 100),
                band: sameCategory ? 0 : 1,
                yourShareCents: yours,
                reasons: reasons
            )
        }

        var points = 0
        var reasons: [String] = []
        if sameCategory {
            points += 40
            reasons.append("same category")
        } else if sameCategoryID {
            points += 26
            reasons.append("same category, different parent")
        }

        var exactFraction = false
        if abs(total - 3 * theirs) <= 1 {
            points += 22
            reasons.append("exactly a third")
            exactFraction = true
        } else if abs(total - 4 * theirs) <= 1 {
            points += 12
            reasons.append("exactly a quarter")
            exactFraction = true
        } else if abs(2 * total - 3 * theirs) <= 1 {
            points += 12
            reasons.append("exactly two thirds")
            exactFraction = true
        }

        let roundShare = yours % 100 == 0
        if roundShare {
            points += 10
            reasons.append("leaves a round \(Money(cents: yours).formatted)")
        }
        if theirs % 100 == 0 {
            points += 5
            reasons.append("round repayment")
        }
        points += proximityPoints(maximum: 8, offset: nonnegativeOffset, window: settleWindow)
        if theirs * 10 > total * 8 || theirs * 10 < total {
            points -= 12
            reasons.append("lopsided share")
        }

        let band: Int?
        if sameCategory && exactFraction {
            band = 2
        } else if sameCategory && roundShare {
            band = 3
        } else {
            band = nil
        }
        return Score(
            score: min(85, max(0, points)),
            band: band,
            yourShareCents: yours,
            reasons: reasons
        )
    }

    private static func proximityPoints(maximum: Int, offset: Int, window: Int) -> Int {
        guard window > 0 else { return 0 }
        let remaining = max(0, window - offset)
        return roundedQuotient(maximum * remaining, by: window)
    }

    private static func roundedQuotient(_ numerator: Int, by denominator: Int) -> Int {
        let quotient = numerator / denominator
        let remainder = numerator % denominator
        let doubled = remainder * 2
        if doubled < denominator { return quotient }
        if doubled > denominator { return quotient + 1 }
        return quotient.isMultiple(of: 2) ? quotient : quotient + 1
    }
}

/// Loose comparison of an Up description with a hand-typed YNAB payee. Used
/// only to decide which pairing to try first, never to reject a match.
public enum PayeeNames {
    static let processorPrefixes = ["sq *", "sq*", "sp ", "sp*", "paypal *", "pp*", "zlr*", "lsp*", "tst*", "ezi*"]

    /// True when the first meaningful words agree ("Market Lane Coffee" and
    /// "Market Lane"), or one name contains the other once spaces and
    /// punctuation are gone.
    public static func alike(_ lhs: String, _ rhs: String) -> Bool {
        let left = tokens(lhs)
        let right = tokens(rhs)
        guard let leftFirst = left.first, let rightFirst = right.first else { return false }
        if leftFirst == rightFirst && leftFirst.count >= 3 { return true }
        let leftCompact = left.joined()
        let rightCompact = right.joined()
        let (shorter, longer) = leftCompact.count <= rightCompact.count
            ? (leftCompact, rightCompact)
            : (rightCompact, leftCompact)
        return shorter.count >= 4 && longer.contains(shorter)
    }

    static func tokens(_ text: String) -> [String] {
        var value = text
            .folding(options: [.diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: "\u{2019}", with: "")
        if let prefix = processorPrefixes.first(where: { value.hasPrefix($0) }) {
            value.removeFirst(prefix.count)
        }
        var words = value
            .split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) })
            .map(String.init)
        while words.first == "the" {
            words.removeFirst()
        }
        return words
    }
}
