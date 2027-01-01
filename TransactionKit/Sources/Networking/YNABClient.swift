import Foundation
import TransactionKit

public protocol YNABClientProtocol: Sendable {
    func fetchBalanceCents(planID: String, accountID: String) async throws -> Int
    func fetchTransactions(planID: String, accountID: String, since: LocalDate) async throws -> [YNABTransaction]
    func fetchCategories(planID: String) async throws -> YNABCategoryList
    /// What each category has left in a month, by category id.
    func fetchCategoryBalances(planID: String, month: LocalDate) async throws -> [String: YNABCategoryBalance]
    func fetchPayees(planID: String) async throws -> [String]
    func createTransactions(planID: String, request: YNABCreateRequest) async throws -> YNABCreateResult
    func markCleared(planID: String, transactionIDs: [String]) async throws
    func fetchPlans() async throws -> [YNABPlanSummary]
    func fetchAccounts(planID: String) async throws -> [YNABAccountSummary]
}

/// What YNAB says it created.
public struct YNABCreateResult: Equatable, Sendable {
    /// The ids of the entries created, each one once, in order of first appearance.
    public let ids: [String]
    /// The transfers among them, as far as YNAB describes them.
    public let transfers: [YNABCreatedTransfer]

    public init(ids: [String], transfers: [YNABCreatedTransfer] = []) {
        self.ids = ids
        self.transfers = transfers
    }
}

/// A transfer YNAB created, with the entry it made itself in the other account.
public struct YNABCreatedTransfer: Equatable, Sendable {
    public let id: String
    public let accountID: String?
    public let cleared: String?
    public let otherSideID: String

    public init(id: String, accountID: String?, cleared: String?, otherSideID: String) {
        self.id = id
        self.accountID = accountID
        self.cleared = cleared
        self.otherSideID = otherSideID
    }
}

/// A YNAB plan as offered in the setup pickers.
public struct YNABPlanSummary: Equatable, Sendable {
    public let id: String
    public let name: String
    public let lastModifiedOn: Date?

    public init(id: String, name: String, lastModifiedOn: Date?) {
        self.id = id
        self.name = name
        self.lastModifiedOn = lastModifiedOn
    }
}

/// An open YNAB account as offered in the setup pickers.
public struct YNABAccountSummary: Equatable, Sendable {
    public let id: String
    public let name: String
    public let type: String
    public let balanceCents: Int
    /// False for a tracking account. A transfer to one needs a category.
    public let onBudget: Bool
    /// The payee that makes a transaction a transfer to this account.
    public let transferPayeeID: String?

    public init(
        id: String,
        name: String,
        type: String,
        balanceCents: Int,
        onBudget: Bool = true,
        transferPayeeID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.type = type
        self.balanceCents = balanceCents
        self.onBudget = onBudget
        self.transferPayeeID = transferPayeeID
    }
}

/// What a category has left in a month.
public struct YNABCategoryBalance: Equatable, Sendable {
    public let cents: Int
    /// YNAB still wants money in it this month to meet its target, and the target isn't snoozed.
    public let isUnderfunded: Bool

    public init(cents: Int, isUnderfunded: Bool) {
        self.cents = cents
        self.isUnderfunded = isUnderfunded
    }
}

/// The categories a person can choose from.
public struct YNABCategoryList: Equatable, Sendable {
    public let groups: [YNABCategoryGroup]
    /// Where income goes. YNAB keeps it in an internal group, so it is kept
    /// apart from `groups`: it is only right for money coming in.
    public let readyToAssign: YNABCategory?

    public init(groups: [YNABCategoryGroup], readyToAssign: YNABCategory?) {
        self.groups = groups
        self.readyToAssign = readyToAssign
    }
}

public struct YNABCategoryGroup: Equatable, Sendable {
    public let id: String
    public let name: String
    public let categories: [YNABCategory]

    public init(id: String, name: String, categories: [YNABCategory]) {
        self.id = id
        self.name = name
        self.categories = categories
    }
}

public struct YNABCategory: Equatable, Sendable {
    public let id: String
    public let name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

public struct YNABClient: YNABClientProtocol, Sendable {
    private let token: String
    private let httpClient: RetryingHTTPClient
    private let baseURL: URL
    private let cache: (any ResponseCache)?

    public init(
        token: String,
        httpClient: RetryingHTTPClient = RetryingHTTPClient(),
        baseURL: URL = URL(string: "https://api.ynab.com/v1")!,
        cache: (any ResponseCache)? = nil
    ) {
        self.token = token
        self.httpClient = httpClient
        self.baseURL = baseURL
        self.cache = cache
    }

    public func fetchBalanceCents(planID: String, accountID: String) async throws -> Int {
        let data = try await fetchWithPlanFallback(
            planID: planID,
            suffix: "accounts/\(accountID)"
        )
        let response: AccountResponse = try decode(data)
        return Money.fromYNAB(
            milliunits: response.data.account.balance,
            transactionID: "account:\(accountID)"
        ).money.cents
    }

    public func fetchTransactions(
        planID: String,
        accountID: String,
        since: LocalDate
    ) async throws -> [YNABTransaction] {
        let data = try await fetchWithPlanFallback(
            planID: planID,
            suffix: "accounts/\(accountID)/transactions",
            queryItems: [URLQueryItem(name: "since_date", value: since.description)]
        )
        let response: YNABResponse = try decode(data)
        if let cache {
            try await cache.store(data, for: .ynabTransactions(planID: planID, accountID: accountID))
        }
        return response.normalizedTransactions().values
    }

    /// YNAB's own groups, which hold nothing a person can choose for spending.
    private static let systemGroupNames: Set<String> = [
        "Internal Master Category", "Credit Card Payments", "Hidden Categories"
    ]

    public func fetchCategories(planID: String) async throws -> YNABCategoryList {
        let data = try await fetchWithPlanFallback(planID: planID, suffix: "categories")
        let response: CategoryResponse = try decode(data)
        let groups = response.data.categoryGroups.compactMap { group -> YNABCategoryGroup? in
            // Not `group.internalFlag` or `group.hidden`: YNAB sets them on people's own groups
            // too, with categories in use. Each category's own flags decide, and a group with
            // none left is dropped below.
            guard !group.deleted,
                  !(group.internalFlag && Self.systemGroupNames.contains(group.name)) else { return nil }
            let categories: [YNABCategory] = group.categories.compactMap { category in
                guard !category.internalFlag, !category.hidden, !category.deleted else { return nil }
                return YNABCategory(id: category.id, name: category.name)
            }
            guard !categories.isEmpty else { return nil }
            return YNABCategoryGroup(id: group.id, name: group.name, categories: categories)
        }
        if let cache { try await cache.store(data, for: .ynabCategories(planID: planID)) }
        let readyToAssign = response.data.categoryGroups.lazy
            .flatMap { group in group.categories.map { (group: group, category: $0) } }
            .first { group, category in
                category.name == "Inflow: Ready to Assign"
                    && (group.internalFlag || category.internalFlag)
                    && !group.deleted && !category.deleted
            }
            .map { YNABCategory(id: $0.category.id, name: "Ready to Assign") }
        return YNABCategoryList(groups: groups, readyToAssign: readyToAssign)
    }

    /// Asks for the month by name, because the balances in `fetchCategories`' answer are those of
    /// the current month in UTC. `month` is any day of it. Not cached.
    public func fetchCategoryBalances(planID: String, month: LocalDate) async throws -> [String: YNABCategoryBalance] {
        let firstDay = try LocalDate(year: month.year, month: month.month, day: 1)
        let data = try await fetchWithPlanFallback(planID: planID, suffix: "months/\(firstDay)")
        let response: MonthResponse = try decode(data)
        return response.data.month.categories.reduce(into: [:]) { balances, category in
            guard !category.deleted else { return }
            balances[category.id] = YNABCategoryBalance(
                cents: Money.fromYNAB(
                    milliunits: category.balance,
                    transactionID: "category:\(category.id)"
                ).money.cents,
                isUnderfunded: category.goalUnderFunded > 0 && !category.isGoalSnoozed
            )
        }
    }

    public func fetchPayees(planID: String) async throws -> [String] {
        let data = try await fetchWithPlanFallback(planID: planID, suffix: "payees")
        let response: PayeeResponse = try decode(data)
        let names = Set(response.data.payees.compactMap { payee in
            !payee.deleted && payee.transferAccountID == nil ? payee.name : nil
        })
        if let cache { try await cache.store(data, for: .ynabPayees(planID: planID)) }
        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    /// YNAB lists a transfer's id twice in `transaction_ids`, so the raw list can be longer than
    /// the request; the result has each id once. The other side of a transfer is only described,
    /// so an answer without it is still a success.
    public func createTransactions(
        planID: String,
        request: YNABCreateRequest
    ) async throws -> YNABCreateResult {
        let body: Data
        do {
            body = try request.encoded()
        } catch {
            throw NetworkError.decodingFailure
        }
        let data = try await sendWithPlanFallback(
            planID: planID,
            suffix: "transactions",
            method: "POST",
            body: body,
            // After a 5xx, YNAB may already have saved these. Repeating the
            // request could enter them twice.
            retriesServerErrors: false
        )
        let response: CreateResponse = try decode(data)
        var seen: Set<String> = []
        let ids = response.data.transactionIDs.filter { seen.insert($0).inserted }
        var described: Set<String> = []
        let transfers = response.data.transactions.compactMap { transaction -> YNABCreatedTransfer? in
            guard let otherSideID = transaction.transferTransactionID,
                  seen.contains(transaction.id),
                  described.insert(transaction.id).inserted else { return nil }
            return YNABCreatedTransfer(
                id: transaction.id,
                accountID: transaction.accountID,
                cleared: transaction.cleared,
                otherSideID: otherSideID
            )
        }
        return YNABCreateResult(ids: ids, transfers: transfers)
    }

    /// Sets existing entries to cleared, and nothing else about them. Setting it twice changes
    /// nothing, so it is retried like a read.
    public func markCleared(planID: String, transactionIDs: [String]) async throws {
        guard !transactionIDs.isEmpty else { return }
        let body: Data
        do {
            body = try JSONEncoder().encode(
                ClearRequest(transactions: transactionIDs.map { ClearRequest.Entry(id: $0) })
            )
        } catch {
            throw NetworkError.decodingFailure
        }
        _ = try await sendWithPlanFallback(
            planID: planID,
            suffix: "transactions",
            method: "PATCH",
            body: body,
            retriesServerErrors: true
        )
    }

    /// Every plan, from `/plans` or, on a 404, `/budgets`. Not cached.
    public func fetchPlans() async throws -> [YNABPlanSummary] {
        let data: Data
        do {
            data = try await httpClient.execute(.authenticated(url: baseURL.appending(path: "plans"), token: token))
        } catch NetworkError.wrongPlanOrAccount {
            data = try await httpClient.execute(.authenticated(url: baseURL.appending(path: "budgets"), token: token))
        }
        let response: PlansResponse = try decode(data)
        return response.data.plans.map {
            YNABPlanSummary(id: $0.id, name: $0.name, lastModifiedOn: $0.lastModifiedOn.flatMap(Self.parseTimestamp))
        }
    }

    /// The plan's open accounts; deleted and closed ones are dropped. Not cached.
    public func fetchAccounts(planID: String) async throws -> [YNABAccountSummary] {
        let data = try await fetchWithPlanFallback(planID: planID, suffix: "accounts")
        let response: AccountsResponse = try decode(data)
        return response.data.accounts
            .filter { !$0.deleted && !$0.closed }
            .map {
                YNABAccountSummary(
                    id: $0.id,
                    name: $0.name,
                    type: $0.type,
                    balanceCents: Money.fromYNAB(milliunits: $0.balance, transactionID: "account:\($0.id)").money.cents,
                    onBudget: $0.onBudget ?? false,
                    transferPayeeID: $0.transferPayeeID
                )
            }
    }

    private static func parseTimestamp(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private func fetchWithPlanFallback(
        planID: String,
        suffix: String,
        queryItems: [URLQueryItem] = []
    ) async throws -> Data {
        do {
            return try await fetch(noun: "plans", planID: planID, suffix: suffix, queryItems: queryItems)
        } catch NetworkError.wrongPlanOrAccount {
            return try await fetch(noun: "budgets", planID: planID, suffix: suffix, queryItems: queryItems)
        }
    }

    private func sendWithPlanFallback(
        planID: String,
        suffix: String,
        method: String,
        body: Data,
        retriesServerErrors: Bool
    ) async throws -> Data {
        func send(_ noun: String) async throws -> Data {
            try await httpClient.execute(
                .authenticated(
                    url: baseURL.appending(path: "\(noun)/\(planID)/\(suffix)"),
                    token: token,
                    method: method,
                    body: body
                ),
                retriesServerErrors: retriesServerErrors
            )
        }
        do {
            return try await send("plans")
        } catch NetworkError.wrongPlanOrAccount {
            return try await send("budgets")
        }
    }

    private func fetch(
        noun: String,
        planID: String,
        suffix: String,
        queryItems: [URLQueryItem]
    ) async throws -> Data {
        let url = baseURL.appending(path: "\(noun)/\(planID)/\(suffix)")
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.queryItems = queryItems.isEmpty ? nil : queryItems
        guard let finalURL = components?.url else { throw NetworkError.invalidURL }
        return try await httpClient.execute(.authenticated(url: finalURL, token: token))
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw NetworkError.decodingFailure
        }
    }
}

private struct AccountResponse: Decodable {
    let data: DataContainer

    struct DataContainer: Decodable {
        let account: Account
    }

    struct Account: Decodable {
        let balance: Int
    }
}

private struct PlansResponse: Decodable {
    let data: DataContainer

    struct DataContainer: Decodable {
        let plans: [Plan]

        enum CodingKeys: String, CodingKey {
            case plans, budgets
        }

        // `/plans` answers with `plans`; the `/budgets` fallback with `budgets`.
        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            plans = try container.decodeIfPresent([Plan].self, forKey: .plans)
                ?? container.decode([Plan].self, forKey: .budgets)
        }
    }

    struct Plan: Decodable {
        let id: String
        let name: String
        let lastModifiedOn: String?

        enum CodingKeys: String, CodingKey {
            case id, name
            case lastModifiedOn = "last_modified_on"
        }
    }
}

private struct AccountsResponse: Decodable {
    let data: DataContainer

    struct DataContainer: Decodable {
        let accounts: [Account]
    }

    struct Account: Decodable {
        let id: String
        let name: String
        let type: String
        let closed: Bool
        let deleted: Bool
        let balance: Int
        let onBudget: Bool?
        let transferPayeeID: String?

        enum CodingKeys: String, CodingKey {
            case id, name, type, closed, deleted, balance
            case onBudget = "on_budget"
            case transferPayeeID = "transfer_payee_id"
        }
    }
}

private struct CreateResponse: Decodable {
    let data: DataContainer

    struct DataContainer: Decodable {
        let transactionIDs: [String]
        let transactions: [Transaction]

        enum CodingKeys: String, CodingKey {
            case transactions
            case transactionIDs = "transaction_ids"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            transactionIDs = try container.decode([String].self, forKey: .transactionIDs)
            // The ids decide whether it worked. Details that can't be read must not make a
            // success look like a failure.
            transactions = (try? container.decodeIfPresent([Transaction].self, forKey: .transactions)) ?? []
        }
    }

    struct Transaction: Decodable {
        let id: String
        let accountID: String?
        let cleared: String?
        let transferTransactionID: String?

        enum CodingKeys: String, CodingKey {
            case id, cleared
            case accountID = "account_id"
            case transferTransactionID = "transfer_transaction_id"
        }
    }
}

private struct ClearRequest: Encodable {
    let transactions: [Entry]

    struct Entry: Encodable {
        let id: String
        let cleared = "cleared"
    }
}

private struct CategoryResponse: Decodable {
    let data: DataContainer

    struct DataContainer: Decodable {
        let categoryGroups: [Group]

        enum CodingKeys: String, CodingKey {
            case categoryGroups = "category_groups"
        }
    }

    struct Group: Decodable {
        let id: String
        let name: String
        let internalFlag: Bool
        let hidden: Bool
        let deleted: Bool
        let categories: [Category]

        enum CodingKeys: String, CodingKey {
            case id, name, hidden, deleted, categories
            case internalFlag = "internal"
        }
    }

    struct Category: Decodable {
        let id: String
        let name: String
        let internalFlag: Bool
        let hidden: Bool
        let deleted: Bool

        enum CodingKeys: String, CodingKey {
            case id, name, hidden, deleted
            case internalFlag = "internal"
        }
    }
}

private struct MonthResponse: Decodable {
    let data: DataContainer

    struct DataContainer: Decodable {
        let month: Month
    }

    struct Month: Decodable {
        let categories: [Category]
    }

    struct Category: Decodable {
        let id: String
        let balance: Int
        let deleted: Bool
        /// In milliunits. Zero without a target.
        let goalUnderFunded: Int
        let isGoalSnoozed: Bool

        enum CodingKeys: String, CodingKey {
            case id, balance, deleted
            case goalUnderFunded = "goal_under_funded"
            case goalSnoozedAt = "goal_snoozed_at"
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            id = try container.decode(String.self, forKey: .id)
            balance = try container.decode(Int.self, forKey: .balance)
            deleted = try container.decode(Bool.self, forKey: .deleted)
            goalUnderFunded = try container.decodeIfPresent(Int.self, forKey: .goalUnderFunded) ?? 0
            // Only whether there is a date: its format must not matter.
            isGoalSnoozed = try container.contains(.goalSnoozedAt) && !container.decodeNil(forKey: .goalSnoozedAt)
        }
    }
}

private struct PayeeResponse: Decodable {
    let data: DataContainer

    struct DataContainer: Decodable {
        let payees: [Payee]
    }

    struct Payee: Decodable {
        let name: String
        let deleted: Bool
        let transferAccountID: String?

        enum CodingKeys: String, CodingKey {
            case name, deleted
            case transferAccountID = "transfer_account_id"
        }
    }
}
