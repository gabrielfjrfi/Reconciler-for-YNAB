import Foundation
import TransactionKit

nonisolated extension LocalDate {
    /// Today on the person's calendar.
    static var today: LocalDate {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        return try! LocalDate(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// A date as the app shows it beside an entry: "Today", or the date itself ("4 Jan"). The
    /// year appears only when the date is more than about six months away.
    func entryText(today: LocalDate = .today) -> String {
        if self == today { return String(localized: "Today") }
        let isNear = abs(days(to: today)) <= 183
        return isNear ? formatted(.dateTime.day().month(.abbreviated)) : fullText
    }

    /// The date with its year, for sentences that send the person to look for an entry in YNAB.
    var fullText: String {
        formatted(.dateTime.day().month(.abbreviated).year())
    }

    private func formatted(_ style: Date.FormatStyle) -> String {
        // Midday, so no time zone or daylight-saving change moves it to another day.
        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        guard let date = Calendar(identifier: .gregorian).date(from: components) else { return description }
        return date.formatted(style)
    }
}
