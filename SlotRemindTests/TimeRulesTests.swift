import Foundation
import Testing

@testable import SlotRemind

/// Week boundaries (docs/app-ios.md §5.4): Monday 00:00 in the display zone, in a zone without DST
/// (Asia/Seoul) and in one with it (Europe/Paris, whose summer time ends on Sunday 2026-10-25).
@Suite("TimeRules")
struct TimeRulesTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt

    /// A fixture instant; a typo shows up as `.distantPast` in the failing comparison.
    static func instant(_ text: String) -> Date {
        ISO8601DateFormatter().date(from: text) ?? .distantPast
    }

    @Test(
        "the week starts on the Monday 00:00 of the display zone",
        arguments: [
            // Wednesday noon in Seoul → Monday 2026-10-05 00:00 KST
            ("2026-10-07T03:00:00Z", "Asia/Seoul", "2026-10-04T15:00:00Z"),
            // Monday 00:00 KST exactly is its own week start
            ("2026-10-04T15:00:00Z", "Asia/Seoul", "2026-10-04T15:00:00Z"),
            // One second before Monday 00:00 KST still belongs to the previous week
            ("2026-10-04T14:59:59Z", "Asia/Seoul", "2026-09-27T15:00:00Z"),
            // Sunday 23:59 KST
            ("2026-10-11T14:59:00Z", "Asia/Seoul", "2026-10-04T15:00:00Z"),
            // Same instant, different zone: Wednesday 05:00 CEST → Monday 2026-10-05 00:00 CEST
            ("2026-10-07T03:00:00Z", "Europe/Paris", "2026-10-04T22:00:00Z"),
            // The DST week: Monday 2026-10-19 00:00 CEST = 22:00Z the day before
            ("2026-10-25T12:00:00Z", "Europe/Paris", "2026-10-18T22:00:00Z"),
            // After the transition, Monday 2026-10-26 00:00 CET = 23:00Z the day before
            ("2026-10-28T12:00:00Z", "Europe/Paris", "2026-10-25T23:00:00Z"),
        ]
    )
    func weekStart(now: String, zone: String, expected: String) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        let start = TimeRules.weekStart(containing: Self.instant(now), in: timeZone)
        #expect(start == (Self.instant(expected)))
    }

    @Test("a week is 168 hours except across a DST transition")
    func weekLength() throws {
        let seoulWeek = TimeRules.weekRange(start: Self.instant("2026-10-04T15:00:00Z"), in: Self.seoul)
        #expect(seoulWeek.upperBound.timeIntervalSince(seoulWeek.lowerBound) == 168 * 3600)

        let parisDSTWeek = TimeRules.weekRange(start: Self.instant("2026-10-18T22:00:00Z"), in: Self.paris)
        #expect(parisDSTWeek.upperBound == Self.instant("2026-10-25T23:00:00Z"))
        #expect(parisDSTWeek.upperBound.timeIntervalSince(parisDSTWeek.lowerBound) == 169 * 3600)
    }

    @Test("week offsets land on Mondays 00:00 through a DST transition")
    func weekOffsets() throws {
        let start = Self.instant("2026-10-18T22:00:00Z")
        #expect(TimeRules.weekStart(start, offsetBy: 1, in: Self.paris) == Self.instant("2026-10-25T23:00:00Z"))
        #expect(TimeRules.weekStart(start, offsetBy: -1, in: Self.paris) == Self.instant("2026-10-11T22:00:00Z"))
        #expect(TimeRules.weekStart(start, offsetBy: 2, in: Self.paris) == Self.instant("2026-11-01T23:00:00Z"))
    }

    @Test("days through the transition keep local midnight")
    func dayOffsets() throws {
        let sunday = Self.instant("2026-10-24T22:00:00Z")  // 2026-10-25 00:00 CEST
        let monday = TimeRules.day(sunday, offsetBy: 1, in: Self.paris)
        #expect(monday == Self.instant("2026-10-25T23:00:00Z"))  // 2026-10-26 00:00 CET: a 25-hour Sunday
        #expect(TimeRules.startOfDay(Self.instant("2026-10-25T12:00:00Z"), in: Self.paris) == sunday)
    }

    @Test(
        "wall-clock minutes",
        arguments: [
            ("2026-10-05T00:00:00Z", "Asia/Seoul", 540, 540),  // 09:00 KST
            ("2026-10-05T01:30:00Z", "Asia/Seoul", 630, 630),
            ("2026-10-05T01:30:20Z", "Asia/Seoul", 630, 631),  // seconds round the end up
            ("2026-10-04T15:00:00Z", "Asia/Seoul", 0, 0),  // midnight
            ("2026-10-25T09:00:00Z", "Europe/Paris", 600, 600),  // 10:00 CET after the transition
            ("2026-10-24T23:30:00Z", "Europe/Paris", 90, 90),  // 01:30 CEST before it
        ]
    )
    func wallClock(text: String, zone: String, floor: Int, ceiling: Int) throws {
        let timeZone = try #require(TimeZone(identifier: zone))
        let date = Self.instant(text)
        #expect(TimeRules.wallClockMinutes(date, in: timeZone) == floor)
        #expect(TimeRules.wallClockMinutesRoundedUp(date, in: timeZone) == ceiling)
    }

    @Test("the local date key names the cache file")
    func localDateKey() throws {
        #expect(TimeRules.localDateKey(Self.instant("2026-10-04T15:00:00Z"), in: Self.seoul) == "2026-10-05")
        #expect(TimeRules.localDateKey(Self.instant("2026-10-04T15:00:00Z"), in: Self.paris) == "2026-10-04")
    }
}
