import Foundation

/// A day of the calendar without a time of day or a zone: the spec's `date`, as a timetable's `valid_from` and
/// `valid_to` are (docs/app-ios.md §5.4). It is never held as an instant — some zone's midnight is the day before
/// or the day after on a device elsewhere — and on the wire it is `YYYY-MM-DD`.
struct LocalDate: Equatable, Hashable, Comparable, Sendable {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on for someone in `timeZone`.
    init(_ date: Date, in timeZone: TimeZone) {
        let components = TimeRules.calendar(in: timeZone).dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year ?? 1, month: components.month ?? 1, day: components.day ?? 1)
    }

    /// `YYYY-MM-DD` and nothing else: the parser alone would also take `2026-9-1`, text after the day, and the 30th
    /// of February as the 2nd of March, so what was read has to write back as the same text.
    init?(apiString: String) {
        guard let date = try? Date(apiString, strategy: Self.wireStyle) else { return nil }
        self.init(date, in: .gmt)
        guard self.apiString == apiString else { return nil }
    }

    /// `YYYY-MM-DD`, for the server.
    var apiString: String {
        startOfDay(in: .gmt).formatted(Self.wireStyle)
    }

    /// The first moment of the day in `timeZone`: local midnight, or what follows it where a clock change skips
    /// midnight. What a date picker is given, and `init(_:in:)` of it in the same zone is this day again.
    func startOfDay(in timeZone: TimeZone) -> Date {
        TimeRules.calendar(in: timeZone).date(from: DateComponents(year: year, month: month, day: day))
            ?? .distantPast
    }

    /// The same day of the month `months` later, or the month's last day when it has no such day
    /// (31 October + 4 months = 28 February).
    func adding(months: Int) -> LocalDate {
        let calendar = TimeRules.calendar(in: .gmt)
        let date = calendar.date(byAdding: .month, value: months, to: startOfDay(in: .gmt))
        return date.map { LocalDate($0, in: .gmt) } ?? self
    }

    func adding(days: Int) -> LocalDate {
        let calendar = TimeRules.calendar(in: .gmt)
        let date = calendar.date(byAdding: .day, value: days, to: startOfDay(in: .gmt))
        return date.map { LocalDate($0, in: .gmt) } ?? self
    }

    static func < (lhs: LocalDate, rhs: LocalDate) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    private static let wireStyle = Date.ISO8601FormatStyle(timeZone: .gmt).year().month().day()
}
