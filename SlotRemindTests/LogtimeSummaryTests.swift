import APIClient
import Foundation
import Testing

@testable import SlotRemind

/// The Home tab's logtime arithmetic (docs/app-ios.md §4 "Home") as tables: a day cut at the cap, the month's sums
/// and what went over, each baseline's progress, the days left in the month and the pace to the next mark — and
/// that the sums are the server's.
@Suite("LogtimeSummary")
struct LogtimeSummaryTests {
    nonisolated static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// Wednesday 2026-10-07 12:00 KST.
    nonisolated static let now = Date(timeIntervalSince1970: 1_791_342_000)

    static func month(
        _ days: [(day: Int, hours: Double)], baselines: [Int] = [40, 80], cap: Int? = 12, zone: String = "Asia/Seoul",
        year: Int = 2026, monthNumber: Int = 10, asOf: Date? = now
    ) -> LogtimeMonth {
        let listed = days.map { entry -> LogtimeDay in
            let seconds = Int(entry.hours * 3600)
            return LogtimeDay(
                date: LocalDate(year: year, month: monthNumber, day: entry.day), seconds: seconds,
                countedSeconds: LogtimeSummary.counted(seconds: seconds, capHours: cap))
        }
        return LogtimeMonth(
            month: LocalDate(year: year, month: monthNumber, day: 1), timeZoneIdentifier: zone, isEnabled: true,
            asOf: asOf, days: listed, totalSeconds: listed.map(\.seconds).reduce(0, +),
            countedSeconds: listed.map(\.countedSeconds).reduce(0, +), baselineHours: baselines, dailyCapHours: cap)
    }

    static let countedCases: [(Int, Int?, Int)] = [
        (3600, 12, 3600), (43_200, 12, 43_200), (48_600, 12, 43_200), (0, 12, 0), (48_600, nil, 48_600),
        (90_000, 24, 86_400), (3600, 1, 3600), (3601, 1, 3600),
    ]

    @Test(
        "a day counts up to the cap, whole without one",
        arguments: countedCases
    )
    func counted(seconds: Int, cap: Int?, expected: Int) {
        #expect(LogtimeSummary.counted(seconds: seconds, capHours: cap) == expected)
    }

    @Test("the month's sums: logged, counted, what went over and on how many days")
    func sums() {
        let summary = LogtimeSummary.make(
            Self.month([(1, 6), (2, 7), (3, 3), (5, 13.5), (6, 12.5), (7, 2.5)]), now: Self.now)
        #expect(summary.totalSeconds == Int(44.5 * 3600))
        #expect(summary.countedSeconds == Int(42.5 * 3600))
        #expect(summary.uncountedSeconds == 2 * 3600)
        #expect(summary.daysOverCap == 2)
        let plain = LogtimeSummary.make(Self.month([(5, 13.5), (6, 1)], cap: nil), now: Self.now)
        #expect(plain.totalSeconds == plain.countedSeconds && plain.uncountedSeconds == 0 && plain.daysOverCap == 0)
        let empty = LogtimeSummary.make(Self.month([]), now: Self.now)
        #expect(empty.totalSeconds == 0 && empty.countedSeconds == 0 && empty.daysOverCap == 0)
    }

    static let baselineCases: [(Int, Int, Double, Int, Bool)] = [
        (40, 0, 0.0, 144_000, false), (40, 72_000, 0.5, 72_000, false), (40, 144_000, 1.0, 0, true),
        (40, 150_000, 1.0, 0, true), (80, 144_000, 0.5, 144_000, false), (0, 10, 1.0, 0, true),
    ]

    @Test(
        "a baseline's progress: fraction at most 1, the time left, reached at the mark",
        arguments: baselineCases
    )
    func baseline(hours: Int, counted: Int, fraction: Double, remaining: Int, reached: Bool) {
        let baseline = LogtimeSummary.baseline(hours: hours, countedSeconds: counted)
        #expect(abs(baseline.fraction - fraction) < 0.0001)
        #expect(baseline.remainingSeconds == remaining && baseline.isReached == reached)
    }

    @Test("the baselines come ascending whatever order the server used, and the next is the first not reached")
    func baselines() {
        let summary = LogtimeSummary.make(
            Self.month([(1, 12), (2, 12), (3, 12), (5, 12)], baselines: [80, 40]), now: Self.now)
        #expect(summary.baselines.map(\.hours) == [40, 80])
        #expect(summary.baselines.map(\.isReached) == [true, false])
        #expect(summary.nextBaseline?.hours == 80 && summary.nextBaseline?.remainingSeconds == 32 * 3600)
        #expect(!summary.isEveryBaselineReached)
        let none = LogtimeSummary.make(Self.month([(1, 12)], baselines: []), now: Self.now)
        #expect(none.baselines.isEmpty && none.nextBaseline == nil && none.secondsPerDayNeeded == nil)
        #expect(!none.isEveryBaselineReached, "no marks: nothing is reached either")
        let all = LogtimeSummary.make(
            Self.month([(1, 12), (2, 12), (3, 12), (5, 12), (6, 12), (7, 12), (8, 12)]), now: Self.now)
        #expect(all.nextBaseline == nil, "84 hours: both marks reached")
        #expect(all.isEveryBaselineReached && all.daysLeft == 25)
    }

    static let daysLeftCases: [(Double, String, Int, Int)] = [
        // 2026-10-07 12:00 KST: 25 days of October left, today included.
        (1_791_342_000.0, "Asia/Seoul", 10, 25),
        // The same instant is 05:00 in Paris on the 7th too.
        (1_791_342_000.0, "Europe/Paris", 10, 25),
        // 2026-10-31 23:30 KST: the last day.
        (1_793_457_000.0, "Asia/Seoul", 10, 1),
        // …which is still the 31st 15:30 in Paris.
        (1_793_457_000.0, "Europe/Paris", 10, 1),
        // 2026-11-01 00:30 KST: October is over there, but it is the 31st 16:30 in Paris.
        (1_793_460_600.0, "Asia/Seoul", 10, 0),
        (1_793_460_600.0, "Europe/Paris", 10, 1),
        // 2026-10-01 00:00 KST: the whole month ahead.
        (1_790_780_400.0, "Asia/Seoul", 10, 31),
        // Another month than now: nothing left to count on.
        (1_791_342_000.0, "Asia/Seoul", 9, 0),
    ]

    @Test(
        "the days left run from today through the month's last day in the month's zone",
        arguments: daysLeftCases
    )
    func daysLeft(now: Double, zone: String, monthNumber: Int, expected: Int) {
        let month = Self.month([], zone: zone, monthNumber: monthNumber)
        #expect(LogtimeSummary.daysLeft(in: month, now: Date(timeIntervalSince1970: now)) == expected)
    }

    @Test("the pace: what each day left has to count for the next mark, rounded up; nil with nothing to reach")
    func pace() {
        // 42.5 h counted on the 7th: 37.5 h to 80 over 25 days = 1.5 h a day.
        let summary = LogtimeSummary.make(
            Self.month([(1, 6), (2, 7), (3, 3), (5, 13.5), (6, 12.5), (7, 2.5)]), now: Self.now)
        #expect(summary.daysLeft == 25)
        #expect(summary.secondsPerDayNeeded == 5400)
        // 1 h to 40 over 25 days: 144 s, rounded up.
        let close = LogtimeSummary.make(Self.month([(1, 12), (2, 12), (3, 12), (5, 3)]), now: Self.now)
        #expect(close.secondsPerDayNeeded == 144)
        let lastDay = LogtimeSummary.make(Self.month([(1, 12)]), now: Date(timeIntervalSince1970: 1_793_457_000))
        #expect(lastDay.daysLeft == 1 && lastDay.secondsPerDayNeeded == 28 * 3600)
        let over = LogtimeSummary.make(Self.month([(1, 12)]), now: Date(timeIntervalSince1970: 1_793_460_600))
        #expect(over.daysLeft == 0 && over.secondsPerDayNeeded == nil)
    }

    @Test("the fixture's sums are the server's: the arithmetic and the spec agree")
    func fixture() throws {
        let month = try #require(
            LogtimeMonth(try Fixtures.decode(Components.Schemas.LogtimeMonth.self, from: "logtime")))
        let summary = LogtimeSummary.make(month, now: Self.now)
        #expect(summary.totalSeconds == month.totalSeconds && summary.countedSeconds == month.countedSeconds)
        #expect(
            month.days.allSatisfy {
                LogtimeSummary.counted(seconds: $0.seconds, capHours: month.dailyCapHours) == $0.countedSeconds
            })
        #expect(summary.daysOverCap == 1 && summary.uncountedSeconds == 5400)
        #expect(summary.baselines.map(\.remainingSeconds) == [9000, 153_000])
    }
}
