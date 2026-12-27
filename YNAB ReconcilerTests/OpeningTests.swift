import Foundation
import Testing
@testable import YNAB_Reconciler

/// The greeting on the opening screen (plan 026).
struct OpeningTests {
    @Test(arguments: [
        (0, "Good evening"), (4, "Good evening"),
        (5, "Good morning"), (11, "Good morning"),
        (12, "Good afternoon"), (16, "Good afternoon"),
        (17, "Good evening"), (23, "Good evening")
    ])
    func greetingFollowsTheHour(hour: Int, expected: String) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Australia/Melbourne"))
        let date = try #require(calendar.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: hour, minute: 30)))
        #expect(Greeting.text(at: date, calendar: calendar) == expected)
    }
}
