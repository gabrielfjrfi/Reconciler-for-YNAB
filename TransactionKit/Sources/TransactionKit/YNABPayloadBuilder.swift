import Foundation

public struct SendSelection: Equatable, Sendable {
    public let rowID: String
    public let categoryID: String?
    public let payee: String

    public init(rowID: String, categoryID: String?, payee: String) {
        self.rowID = rowID
        self.categoryID = categoryID
        self.payee = payee
    }
}

public struct YNABCreateTransaction: Codable, Equatable, Sendable {
    public let accountID: String
    public let date: LocalDate
    public let amount: Int
    /// Set only for a transfer: the target account's transfer payee. YNAB then
    /// creates the other side itself.
    public let payeeID: String?
    /// Nil for a transfer.
    public let payeeName: String?
    /// Nil for a transfer between two on-budget accounts.
    public let categoryID: String?
    public let memo: String
    public let cleared: String
    public let approved: Bool

    public init(
        accountID: String,
        date: LocalDate,
        amount: Int,
        payeeName: String,
        categoryID: String,
        memo: String = "Added by Reconciler for YNAB",
        cleared: String,
        approved: Bool = true
    ) {
        self.accountID = accountID
        self.date = date
        self.amount = amount
        payeeID = nil
        self.payeeName = payeeName
        self.categoryID = categoryID
        self.memo = memo
        self.cleared = cleared
        self.approved = approved
    }

    /// One side of a transfer: a transfer payee, no payee name, no category.
    public init(
        accountID: String,
        date: LocalDate,
        amount: Int,
        transferPayeeID: String,
        memo: String = "Added by Reconciler for YNAB",
        cleared: String,
        approved: Bool = true
    ) {
        self.accountID = accountID
        self.date = date
        self.amount = amount
        payeeID = transferPayeeID
        payeeName = nil
        categoryID = nil
        self.memo = memo
        self.cleared = cleared
        self.approved = approved
    }

    private enum CodingKeys: String, CodingKey {
        case accountID = "account_id"
        case date
        case amount
        case payeeID = "payee_id"
        case payeeName = "payee_name"
        case categoryID = "category_id"
        case memo
        case cleared
        case approved
    }
}

public struct YNABCreateRequest: Codable, Equatable, Sendable {
    public let transactions: [YNABCreateTransaction]

    public init(transactions: [YNABCreateTransaction]) {
        self.transactions = transactions
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

public struct PreparedSend: Equatable, Sendable {
    public let request: YNABCreateRequest
    public let sourceIDs: [[String]]
    public let rejections: [SendRejection]
    public let skippedLoggedRowIDs: [String]

    public init(
        request: YNABCreateRequest,
        sourceIDs: [[String]],
        rejections: [SendRejection],
        skippedLoggedRowIDs: [String]
    ) {
        self.request = request
        self.sourceIDs = sourceIDs
        self.rejections = rejections
        self.skippedLoggedRowIDs = skippedLoggedRowIDs
    }
}

public struct SendRejection: Equatable, Sendable {
    public enum Reason: Equatable, Sendable {
        case missingCategory
        case emptyPayee
        case unknownRow
        case unassignedShare
        /// The linked YNAB account has no known transfer payee.
        case missingTransferPayee
        /// A move to or from a Saver that isn't linked to a YNAB account yet.
        case unlinkedSaver
    }

    public let rowID: String
    public let reason: Reason

    public init(rowID: String, reason: Reason) {
        self.rowID = rowID
        self.reason = reason
    }
}

/// Interest still to enter, and the YNAB account of the Saver it was paid into.
public struct InterestToEnter: Equatable, Sendable {
    public let transaction: UpTransaction
    public let accountID: String

    public init(transaction: UpTransaction, accountID: String) {
        self.transaction = transaction
        self.accountID = accountID
    }
}

public struct YNABPayloadBuilder: Sendable {
    public init() {}

    /// Creates for Saver interest (SPEC.md §12), each in its Saver's own YNAB account. Rejects
    /// and skips rows as `build` does.
    public func buildInterest(
        missing: [InterestToEnter],
        selections: [SendSelection],
        pushedIDs: Set<String>
    ) -> PreparedSend {
        let missingByID = Dictionary(missing.map { ($0.transaction.id, $0) }, uniquingKeysWith: { first, _ in first })
        var transactions: [YNABCreateTransaction] = []
        var sourceIDs: [[String]] = []
        var rejections: [SendRejection] = []
        var skippedLoggedRowIDs: [String] = []

        for selection in selections {
            let categoryID = selection.categoryID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !categoryID.isEmpty else {
                rejections.append(.init(rowID: selection.rowID, reason: .missingCategory))
                continue
            }
            let payee = selection.payee.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !payee.isEmpty else {
                rejections.append(.init(rowID: selection.rowID, reason: .emptyPayee))
                continue
            }
            guard let interest = missingByID[selection.rowID] else {
                rejections.append(.init(rowID: selection.rowID, reason: .unknownRow))
                continue
            }
            guard !pushedIDs.contains(selection.rowID) else {
                skippedLoggedRowIDs.append(selection.rowID)
                continue
            }
            transactions.append(
                YNABCreateTransaction(
                    accountID: interest.accountID,
                    date: interest.transaction.date,
                    amount: interest.transaction.money.ynabMilliunits,
                    payeeName: String(payee.prefix(200)),
                    categoryID: categoryID,
                    cleared: "cleared"
                )
            )
            sourceIDs.append([selection.rowID])
        }

        return PreparedSend(
            request: YNABCreateRequest(transactions: transactions),
            sourceIDs: sourceIDs,
            rejections: rejections,
            skippedLoggedRowIDs: skippedLoggedRowIDs
        )
    }

    public func build(
        reconciliation: Reconciliation,
        upTransactions: [UpTransaction],
        selections: [SendSelection],
        accountID: String,
        heldStatus: String,
        pushedIDs: Set<String>,
        transferPayeeIDs: [String: String] = [:],
        unlinkedSaverUpIDs: Set<String> = []
    ) -> PreparedSend {
        let upByID = Dictionary(uniqueKeysWithValues: upTransactions.map { ($0.id, $0) })
        let addsByID = Dictionary(uniqueKeysWithValues: reconciliation.adds.map { ($0.upID, $0) })
        let sharesByID = Dictionary(uniqueKeysWithValues: reconciliation.shareBlocks.map { ($0.depositID, $0) })

        var transactions: [YNABCreateTransaction] = []
        var sourceIDs: [[String]] = []
        var rejections: [SendRejection] = []
        var skippedLoggedRowIDs: [String] = []

        for selection in selections {
            // Never spending, whatever category the row was given earlier.
            guard !unlinkedSaverUpIDs.contains(selection.rowID) else {
                rejections.append(.init(rowID: selection.rowID, reason: .unlinkedSaver))
                continue
            }

            if let add = addsByID[selection.rowID], let account = add.transferYNABAccountID {
                guard let payeeID = transferPayeeIDs[account] else {
                    rejections.append(.init(rowID: selection.rowID, reason: .missingTransferPayee))
                    continue
                }
                guard !pushedIDs.contains(add.upID) else {
                    skippedLoggedRowIDs.append(selection.rowID)
                    continue
                }
                transactions.append(
                    YNABCreateTransaction(
                        accountID: accountID,
                        date: add.date,
                        amount: add.cents * 10,
                        transferPayeeID: payeeID,
                        cleared: add.cleared
                    )
                )
                sourceIDs.append([add.upID])
                continue
            }

            let categoryID = selection.categoryID?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard let categoryID, !categoryID.isEmpty else {
                rejections.append(.init(rowID: selection.rowID, reason: .missingCategory))
                continue
            }

            let trimmedPayee = selection.payee.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedPayee.isEmpty else {
                rejections.append(.init(rowID: selection.rowID, reason: .emptyPayee))
                continue
            }
            let payee = String(trimmedPayee.prefix(200))

            if let add = addsByID[selection.rowID],
               let transaction = upByID[add.upID] {
                guard !pushedIDs.contains(add.upID) else {
                    skippedLoggedRowIDs.append(selection.rowID)
                    continue
                }
                transactions.append(
                    YNABCreateTransaction(
                        accountID: accountID,
                        date: add.date,
                        amount: add.cents * 10,
                        payeeName: payee,
                        categoryID: categoryID,
                        cleared: add.cleared
                    )
                )
                sourceIDs.append([transaction.id])
                continue
            }

            if let block = sharesByID[selection.rowID] {
                guard let purchaseID = block.chosenPurchaseID,
                      let purchase = upByID[purchaseID],
                      let repayment = upByID[block.depositID] else {
                    rejections.append(.init(rowID: selection.rowID, reason: .unassignedShare))
                    continue
                }
                let ids = [purchase.id, repayment.id]
                guard ids.allSatisfy({ !pushedIDs.contains($0) }) else {
                    skippedLoggedRowIDs.append(selection.rowID)
                    continue
                }
                let shareCents = purchase.money.cents + repayment.money.cents
                transactions.append(
                    YNABCreateTransaction(
                        accountID: accountID,
                        date: purchase.date,
                        amount: shareCents * 10,
                        payeeName: payee,
                        categoryID: categoryID,
                        cleared: purchase.status == "HELD" ? heldStatus : "cleared"
                    )
                )
                sourceIDs.append(ids)
                continue
            }

            rejections.append(.init(rowID: selection.rowID, reason: .unknownRow))
        }

        return PreparedSend(
            request: YNABCreateRequest(transactions: transactions),
            sourceIDs: sourceIDs,
            rejections: rejections,
            skippedLoggedRowIDs: skippedLoggedRowIDs
        )
    }
}
