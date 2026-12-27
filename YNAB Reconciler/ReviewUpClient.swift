import Foundation
import Networking
import TransactionKit

/// The App Review switch. Typing this public token into the Up token field makes the app use
/// built-in demo Up data instead of calling Up; everything on the YNAB side stays real.
/// The value is not a secret: it only turns on demo data.
nonisolated enum ReviewDemo {
    static let upToken = "reconciler-app-review-demo"

    /// Compares after trimming whitespace and newlines; case-sensitive.
    static func isReviewToken(_ token: String) -> Bool {
        token.trimmingCharacters(in: .whitespacesAndNewlines) == upToken
    }
}

/// An Up client for the review token. Never touches the network.
nonisolated struct ReviewUpClient: UpClientProtocol {
    static let accountID = "review-spending"
    static let balanceCents = 123_456

    /// Description, amount in cents and how many days before today, in Up's order.
    private static let rows: [(description: String, cents: Int, daysAgo: Int)] = [
        ("Harvest Grocer", -6_420, 0),
        ("City Transit", -450, 1),
        ("Corner Cafe", -680, 1),
        ("Parkside Bakery", -1_200, 2),
        ("Northside Hardware", -3_895, 3),
        ("Pixel Electronics", -12_900, 4),
        ("Noodle House", -2_740, 5),
        ("Salary", 250_000, 6)
    ]

    func ping() async throws {}

    func fetchAccounts() async throws -> [UpAccountSummary] {
        [
            UpAccountSummary(
                id: Self.accountID,
                displayName: "Spending",
                accountType: "TRANSACTIONAL",
                balanceCents: try await fetchBalanceCents(accountID: Self.accountID),
                ownershipType: "INDIVIDUAL"
            )
        ]
    }

    func fetchBalanceCents(accountID: String?) async throws -> Int {
        Self.balanceCents
    }

    func fetchTransactions(
        since: LocalDate,
        timeZone: TimeZone,
        accountID: String?,
        progress: (@concurrent @Sendable (UpFetchProgress) async -> Void)?
    ) async throws -> [UpTransaction] {
        let transactions = try Self.transactions(since: since, timeZone: timeZone, now: Date())
            .filter { $0.date >= since }
        await progress?(UpFetchProgress(pagesFetched: 1, transactionsFetched: transactions.count))
        return transactions
    }

    /// The demo rows, each dated `max(today - daysAgo, since)` so all fall in the reconcile
    /// window even on the 1st of the month. IDs are stable so the pushed log recognises them.
    static func transactions(since: LocalDate, timeZone: TimeZone, now: Date) throws -> [UpTransaction] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = timeZone
        let decoder = JSONDecoder()
        let todayNoon = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: now) ?? now

        return try rows.enumerated().map { index, row in
            guard let shifted = calendar.date(byAdding: .day, value: -row.daysAgo, to: todayNoon) else {
                throw LocalDate.DateError.invalidDate
            }
            let parts = calendar.dateComponents([.year, .month, .day], from: shifted)
            let shiftedDate = try LocalDate(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0)
            let date = max(shiftedDate, since)
            let noon = calendar.date(
                from: DateComponents(year: date.year, month: date.month, day: date.day, hour: 12)
            ) ?? shifted
            let json: [String: Any] = [
                "id": "review-up-\(index + 1)",
                "attributes": [
                    "status": "SETTLED",
                    "description": row.description,
                    "transactionType": row.cents > 0 ? "Deposit" : "Purchase",
                    "createdAt": formatter.string(from: noon),
                    "amount": ["valueInBaseUnits": row.cents]
                ]
            ]
            let data = try JSONSerialization.data(withJSONObject: json)
            return try decoder.decode(UpTransaction.self, from: data)
        }
    }
}
