import APIClient
import Foundation

/// One month of logtime as `GET /me/logtime` mirrors it from the intra (docs/app-ios.md §4 "Home", §6): the time
/// the user was logged in at a campus computer, summed per calendar day of the campus's zone. Days without a total
/// are not listed. The campus's monthly baselines and its daily cap come along, so the screen can say where the
/// month stands; `LogtimeSummary` does the arithmetic from `days`.
struct LogtimeMonth: Equatable, Sendable {
    /// The first day of the month, in `timeZoneIdentifier`.
    let month: LocalDate
    /// IANA zone the days are cut in: the campus's, or the user's own when the campus is unknown.
    let timeZoneIdentifier: String
    /// Whether the mirror is on for this account; the rest is empty when it is not, and the screen hides it.
    let isEnabled: Bool
    /// The instant the totals count up to; nil until the worker has read the intra once.
    let asOf: Date?
    /// Ascending; days without a total are left out.
    let days: [LogtimeDay]
    /// The intra's total, never cut at the cap.
    let totalSeconds: Int
    /// Each day cut at `dailyCapHours`; equal to `totalSeconds` without a cap.
    let countedSeconds: Int
    /// The campus's monthly reference marks in hours, ascending (Gyeongsan: 40 and 80); empty for a campus
    /// without one.
    let baselineHours: [Int]
    /// The most of one day the campus counts (Gyeongsan: 12); nil for a campus without a cap.
    let dailyCapHours: Int?

    /// The zone the days are cut in, as this device knows it; the device's own for a name it does not.
    var timeZone: TimeZone { TimeZone(identifier: timeZoneIdentifier) ?? .current }
}

struct LogtimeDay: Equatable, Sendable {
    /// A calendar day in the month's zone.
    let date: LocalDate
    /// Logged-in time that day, as the intra has it.
    let seconds: Int
    /// `seconds` cut at the month's daily cap; equal to `seconds` without one.
    let countedSeconds: Int
}

// MARK: - From the generated schemas

extension LogtimeMonth {
    /// nil when `month` is not `YYYY-MM`: the one thing the schema does not type, and nothing can be shown
    /// without it.
    init?(_ schema: Components.Schemas.LogtimeMonth) {
        guard let month = LocalDate(firstDayOfMonth: schema.month) else { return nil }
        self.month = month
        timeZoneIdentifier = schema.time_zone
        isEnabled = schema.enabled
        asOf = schema.as_of
        days = schema.days.compactMap(LogtimeDay.init)
        totalSeconds = schema.total_seconds
        countedSeconds = schema.counted_seconds
        baselineHours = schema.baseline_hours
        dailyCapHours = schema.daily_cap_hours
    }
}

extension LogtimeDay {
    /// nil for a day that is not `YYYY-MM-DD`; such a day is dropped, not the month.
    init?(_ schema: Components.Schemas.LogtimeDay) {
        guard let date = LocalDate(apiString: schema.date) else { return nil }
        self.date = date
        seconds = schema.seconds
        countedSeconds = schema.counted_seconds
    }
}

extension LocalDate {
    /// `YYYY-MM` and nothing else, as the first day of that month; nil otherwise.
    init?(firstDayOfMonth text: String) {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard
            parts.count == 2, parts[0].count == 4, parts[1].count == 2,
            let year = Int(parts[0]), let month = Int(parts[1]), (1...12).contains(month)
        else {
            return nil
        }
        self.init(year: year, month: month, day: 1)
    }

    /// `YYYY-MM` of this day.
    var monthString: String {
        String(format: "%04d-%02d", year, month)
    }
}
