#if DEBUG
    import APIClient
    import Foundation

    /// The month of logtime behind `-uiTesting`, the previews and the tests (docs/app-ios.md §9): the pattern the
    /// server's demo seed lays down (`internal/demo/seed.go`), hung on the day the app is started — weekdays five,
    /// six or seven hours by the day of the week, Saturdays three, Sundays nothing, today a morning's worth, and the
    /// nearest day before today that is not a Sunday a long one over the daily cap. The campus is Gyeongsan-like:
    /// marks at 40 and 80 hours, a day counted up to 12.
    enum SampleLogtime {
        static let baselineHours = [40, 80]
        static let dailyCapHours = 12
        /// The one day over the cap: a crunch before a deadline, so the cap shows at work.
        static let longDayHours = 13.5
        static let todayHours = 2.5

        /// `getLogtime` for `requested` (`YYYY-MM`, nil for the current month): the pattern for the current month
        /// in `timeZone`, an empty month for any other — the fake server keeps no history.
        static func month(
            requested: String?, now: Date, asOf: Date, timeZone: TimeZone
        ) -> Components.Schemas.LogtimeMonth {
            let current = LocalDate(now, in: timeZone).monthString
            let month = requested ?? current
            let listed = month == current ? days(now: now, timeZone: timeZone) : []
            return Components.Schemas.LogtimeMonth(
                month: month, time_zone: timeZone.identifier, enabled: true, as_of: asOf, days: listed,
                total_seconds: listed.map(\.seconds).reduce(0, +),
                counted_seconds: listed.map(\.counted_seconds).reduce(0, +), baseline_hours: baselineHours,
                daily_cap_hours: dailyCapHours)
        }

        /// The days of the current month up to today, as the seed lays them; each day's `counted_seconds` is its
        /// `seconds` cut at the cap, as the server reads it back.
        static func days(now: Date, timeZone: TimeZone) -> [Components.Schemas.LogtimeDay] {
            let today = LocalDate(now, in: timeZone)
            let calendar = TimeRules.calendar(in: timeZone)
            func weekday(_ day: Int) -> Int {
                // Sunday = 0 … Saturday = 6, as the seed counts them.
                let date = LocalDate(year: today.year, month: today.month, day: day).startOfDay(in: timeZone)
                return calendar.component(.weekday, from: date) - 1
            }
            var longDay: Int?
            for day in stride(from: today.day - 1, through: 1, by: -1) where weekday(day) != 0 {
                longDay = day
                break
            }
            var days: [Components.Schemas.LogtimeDay] = []
            for day in 1...today.day {
                let hours: Double
                switch weekday(day) {
                case 0:
                    continue
                case 6:
                    hours = 3
                case let weekday:
                    hours = 5 + Double(weekday % 3)
                }
                let worked: Double
                if day == today.day {
                    worked = todayHours
                } else if day == longDay {
                    worked = longDayHours
                } else {
                    worked = hours
                }
                let seconds = Int(worked * 3600)
                days.append(
                    .init(
                        date: LocalDate(year: today.year, month: today.month, day: day).apiString, seconds: seconds,
                        counted_seconds: min(seconds, dailyCapHours * 3600)))
            }
            return days
        }
    }
#endif
