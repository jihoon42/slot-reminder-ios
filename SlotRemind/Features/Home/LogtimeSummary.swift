import Foundation

/// What the Home tab says about the month's logtime (docs/app-ios.md §4 "Home"), computed from the days the server
/// lists: the month's total, what counts once each day is cut at the campus's cap, how far each baseline is, and
/// what a day has to count from here on to reach the next one. Pure, so the tables in `LogtimeSummaryTests` cover
/// it; by the spec's definitions the sums equal the server's `total_seconds` and `counted_seconds`.
struct LogtimeSummary: Equatable, Sendable {
    /// One of the campus's monthly marks and where the month stands to it.
    struct Baseline: Equatable, Sendable {
        let hours: Int
        /// Counted time over the mark, at most 1.
        let fraction: Double
        /// What is left to the mark; 0 once it is reached.
        let remainingSeconds: Int

        var isReached: Bool { remainingSeconds == 0 }
    }

    /// The intra's total: every day as logged.
    let totalSeconds: Int
    /// Every day cut at the cap, summed: what the campus counts.
    let countedSeconds: Int
    /// Days whose logged time went over the cap.
    let daysOverCap: Int
    /// The marks, ascending.
    let baselines: [Baseline]
    /// Days from today through the month's last day, today included, in the month's zone; 0 when the month is
    /// not the current one there.
    let daysLeft: Int

    /// What went over the cap and does not count.
    var uncountedSeconds: Int { totalSeconds - countedSeconds }

    /// The first mark not reached yet.
    var nextBaseline: Baseline? { baselines.first { !$0.isReached } }

    /// There are marks and every one is reached: nothing is left to pace towards.
    var isEveryBaselineReached: Bool { !baselines.isEmpty && nextBaseline == nil }

    /// What each of the days left has to count for the next mark to be reached by the end of the month; nil
    /// without a mark to reach or a day left.
    var secondsPerDayNeeded: Int? {
        guard let next = nextBaseline, daysLeft > 0 else { return nil }
        return Int((Double(next.remainingSeconds) / Double(daysLeft)).rounded(.up))
    }

    static func make(_ month: LogtimeMonth, now: Date) -> LogtimeSummary {
        let total = month.days.map(\.seconds).reduce(0, +)
        let countedTotal = month.days.map { counted(seconds: $0.seconds, capHours: month.dailyCapHours) }
            .reduce(0, +)
        let capSeconds = month.dailyCapHours.map { $0 * 3600 }
        let over = capSeconds.map { cap in month.days.filter { $0.seconds > cap }.count } ?? 0
        return LogtimeSummary(
            totalSeconds: total, countedSeconds: countedTotal, daysOverCap: over,
            baselines: month.baselineHours.sorted().map { baseline(hours: $0, countedSeconds: countedTotal) },
            daysLeft: daysLeft(in: month, now: now))
    }

    /// A day's time as the campus counts it: cut at the cap, as it is without one.
    static func counted(seconds: Int, capHours: Int?) -> Int {
        guard let capHours else { return seconds }
        return min(seconds, capHours * 3600)
    }

    static func baseline(hours: Int, countedSeconds: Int) -> Baseline {
        let mark = hours * 3600
        guard mark > 0 else { return Baseline(hours: hours, fraction: 1, remainingSeconds: 0) }
        return Baseline(
            hours: hours, fraction: min(Double(countedSeconds) / Double(mark), 1),
            remainingSeconds: max(mark - countedSeconds, 0))
    }

    /// Today through the month's last day in the month's zone, when `now` falls in that month there.
    static func daysLeft(in month: LogtimeMonth, now: Date) -> Int {
        let zone = month.timeZone
        let today = LocalDate(now, in: zone)
        guard today.year == month.month.year, today.month == month.month.month else { return 0 }
        let calendar = TimeRules.calendar(in: zone)
        let days = calendar.range(of: .day, in: .month, for: month.month.startOfDay(in: zone))?.count ?? today.day
        return max(days - today.day + 1, 0)
    }
}
