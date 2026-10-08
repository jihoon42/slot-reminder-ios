import Foundation

/// The time rules of docs/app-ios.md §5.4: server instants are UTC, everything the user sees is in one zone
/// (`TimeZone.current` in the app, a parameter here so tests can pin it), and weeks always start on Monday.
enum TimeRules {
    static let minutesPerDay = 24 * 60

    /// Gregorian, Monday first, in `timeZone`. Every date computation in the app goes through this calendar.
    static func calendar(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }

    /// Monday 00:00 of the week that contains `date`, as an instant.
    static func weekStart(containing date: Date, in timeZone: TimeZone) -> Date {
        let calendar = calendar(in: timeZone)
        if let interval = calendar.dateInterval(of: .weekOfYear, for: date) {
            return interval.start
        }
        // Unreachable for the Gregorian calendar; kept so the function cannot trap.
        let day = calendar.startOfDay(for: date)
        let daysSinceMonday = (calendar.component(.weekday, from: day) + 5) % 7
        return calendar.date(byAdding: .day, value: -daysSinceMonday, to: day) ?? day
    }

    /// `[Monday 00:00, next Monday 00:00)`. 168 hours except in a week with a DST transition.
    static func weekRange(start: Date, in timeZone: TimeZone) -> Range<Date> {
        start..<weekStart(start, offsetBy: 1, in: timeZone)
    }

    /// The Monday `weeks` weeks after (or, negative, before) `start`, which must itself be a Monday 00:00.
    static func weekStart(_ start: Date, offsetBy weeks: Int, in timeZone: TimeZone) -> Date {
        calendar(in: timeZone).date(byAdding: .day, value: 7 * weeks, to: start)
            ?? start.addingTimeInterval(TimeInterval(7 * weeks) * 86_400)
    }

    static func startOfDay(_ date: Date, in timeZone: TimeZone) -> Date {
        calendar(in: timeZone).startOfDay(for: date)
    }

    /// The local midnight `days` days after `day` (itself a local midnight). Crosses DST transitions correctly.
    static func day(_ day: Date, offsetBy days: Int, in timeZone: TimeZone) -> Date {
        calendar(in: timeZone).date(byAdding: .day, value: days, to: day)
            ?? day.addingTimeInterval(TimeInterval(days) * 86_400)
    }

    /// Wall-clock minutes after local midnight (`10:30` → 630), seconds dropped. On the 25-hour day a DST
    /// transition makes, the repeated hour maps onto the same minutes twice; the grid accepts that (§7).
    static func wallClockMinutes(_ date: Date, in timeZone: TimeZone) -> Int {
        let components = calendar(in: timeZone).dateComponents([.hour, .minute], from: date)
        return (components.hour ?? 0) * 60 + (components.minute ?? 0)
    }

    /// The quarter hour at or after `date`, on the wall clock of `timeZone`: 10:07 → 10:15, 10:15:00 → 10:15,
    /// 10:15:01 → 10:30. 42 opens slots in quarter hours, and every zone's offset is a multiple of fifteen minutes
    /// (Kathmandu's +05:45 included), so this is also the next slot boundary. Across a DST transition the wall
    /// clock may repeat or skip an hour; the result is still the instant a few minutes ahead.
    static func quarterHourCeiling(_ date: Date, in timeZone: TimeZone) -> Date {
        let components = calendar(in: timeZone).dateComponents([.minute, .second, .nanosecond], from: date)
        let minute = components.minute ?? 0
        let second = components.second ?? 0
        let nanosecond = components.nanosecond ?? 0
        let past = minute % 15
        if past == 0, second == 0, nanosecond == 0 {
            return date
        }
        let ahead = TimeInterval((15 - past) * 60 - second) - TimeInterval(nanosecond) / 1_000_000_000
        return date.addingTimeInterval(ahead)
    }

    /// `wallClockMinutes` rounded up when `date` has seconds, so an end time never lands before it should.
    static func wallClockMinutesRoundedUp(_ date: Date, in timeZone: TimeZone) -> Int {
        let components = calendar(in: timeZone).dateComponents([.hour, .minute, .second], from: date)
        let minutes = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        return (components.second ?? 0) > 0 ? minutes + 1 : minutes
    }

    /// `yyyy-MM-dd` of `date` in `timeZone`; the agenda cache's file name for a week start.
    static func localDateKey(_ date: Date, in timeZone: TimeZone) -> String {
        let components = calendar(in: timeZone).dateComponents([.year, .month, .day], from: date)
        let year = components.year ?? 0
        let month = components.month ?? 0
        let day = components.day ?? 0
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
}
