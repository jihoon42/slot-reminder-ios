import Foundation
import Testing

@testable import SlotRemind

/// The detail sheet's words (docs/app-ios.md §4). The tests run in English (the scheme's test language); spaces are
/// normalised because ICU puts thin and narrow no-break spaces around dashes and before AM/PM.
@Suite("DetailText")
struct DetailTextTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt
    static let english = Locale(identifier: "en_US")
    static let french = Locale(identifier: "fr_FR")

    /// A wall-clock time on a day of October 2026.
    static func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, in zone: TimeZone = seoul) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: zone).date(from: components) ?? .distantPast
    }

    static func plain(_ text: String) -> String {
        String(text.map { $0.isWhitespace ? " " : $0 })
    }

    static func window(from start: Date, to end: Date, chunks: Int) -> AgendaItem {
        .slotWindow(SlotWindow(beginAt: start, endAt: end, chunkCount: chunks, conflicts: []))
    }

    static func event(from start: Date, to end: Date, allDay: Bool = false) -> AgendaItem {
        .event(
            PersonalEvent(
                id: 1, title: "Hackathon", startsAt: start, endsAt: end, isAllDay: allDay, location: nil, memo: nil,
                color: nil))
    }

    @Test("an item is dated with its weekday, its day and its times, in the display zone")
    func timeRange() {
        let window = Self.window(from: Self.at(5, 16), to: Self.at(5, 16, 30), chunks: 2)
        let seoul = DetailText.timeRange(of: window, timeZone: Self.seoul, locale: Self.english)
        #expect(Self.plain(seoul) == "Mon, Oct 5, 4:00 – 4:30 PM")
        let paris = DetailText.timeRange(of: window, timeZone: Self.paris, locale: Self.english)
        #expect(Self.plain(paris) == "Mon, Oct 5, 9:00 – 9:30 AM")
        let french = DetailText.timeRange(of: window, timeZone: Self.seoul, locale: Self.french)
        #expect(french.contains("lun.") && french.contains("16:00") && french.contains("16:30"), "\(french)")
    }

    @Test("an item that runs past midnight names both days")
    func timeRangeAcrossMidnight() {
        let night = Self.event(from: Self.at(8, 23), to: Self.at(9, 0, 30))
        let text = Self.plain(DetailText.timeRange(of: night, timeZone: Self.seoul, locale: Self.english))
        // ICU decides how the two ends are joined ("Thu, Oct 8 at 11:00 PM – Fri, Oct 9 at 12:30 AM" on iOS 27).
        #expect(text.hasPrefix("Thu, Oct 8"), "\(text)")
        #expect(text.contains("11:00 PM") && text.contains("Fri, Oct 9") && text.hasSuffix("12:30 AM"), "\(text)")
    }

    @Test("an all-day event is dated with its days and no times")
    func timeRangeAllDay() {
        let oneDay = Self.event(from: Self.at(9), to: Self.at(10), allDay: true)
        #expect(DetailText.timeRange(of: oneDay, timeZone: Self.seoul, locale: Self.english) == "Fri, Oct 9")
        let twoDays = Self.event(from: Self.at(9), to: Self.at(11), allDay: true)
        let text = DetailText.timeRange(of: twoDays, timeZone: Self.seoul, locale: Self.english)
        #expect(Self.plain(text) == "Fri, Oct 9 – Sat, Oct 10")
    }

    @Test("a conflict is dated like an item, with the day it is on")
    func conflictTimeRange() {
        let text = DetailText.timeRange(
            from: Self.at(5, 15, 30), to: Self.at(5, 17), timeZone: Self.seoul, locale: Self.english)
        #expect(Self.plain(text) == "Mon, Oct 5, 3:30 – 5:00 PM")
    }

    @Test(
        "the length is in hours and minutes",
        arguments: [(15, "15 min"), (30, "30 min"), (45, "45 min"), (60, "1 hr"), (90, "1 hr, 30 min")]
    )
    func length(minutes: Int, expected: String) {
        let start = Self.at(5, 16)
        let window = Self.window(
            from: start, to: start.addingTimeInterval(TimeInterval(minutes * 60)), chunks: minutes / 15)
        #expect(Self.plain(DetailText.length(of: window, locale: Self.english)) == expected)
    }

    @Test("an all-day event lasts whole days, also on the 25-hour day that ends summer time")
    func lengthAllDay() {
        let twoDays = Self.event(from: Self.at(9), to: Self.at(11), allDay: true)
        #expect(Self.plain(DetailText.length(of: twoDays, locale: Self.english)) == "2 days")
        let longSunday = Self.event(from: Self.at(25, in: Self.paris), to: Self.at(26, in: Self.paris), allDay: true)
        #expect(longSunday.endsAt.timeIntervalSince(longSunday.startsAt) == 25 * 3600)
        #expect(Self.plain(DetailText.length(of: longSunday, locale: Self.english)) == "1 day")
    }

    @Test("a slot window is counted in its 15-minute slots", arguments: [(1, "1 × 15 min"), (4, "4 × 15 min")])
    func chunks(count: Int, expected: String) {
        #expect(Self.plain(DetailText.chunks(count, locale: Self.english)) == expected)
    }

    @Test("an evaluation's status has a name")
    func status() {
        #expect(DetailText.statusName(.scheduled) == "Scheduled")
        #expect(DetailText.statusName(.completed) == "Completed")
        #expect(DetailText.statusName(.cancelled) == "Cancelled")
    }
}
