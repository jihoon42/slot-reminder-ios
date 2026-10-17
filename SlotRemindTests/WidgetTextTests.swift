import Foundation
import Testing

@testable import SlotRemind

/// The widget's times (design.md §4.2): `FormatStyle` in the display zone, English exactly and ko·fr by what
/// they contain. The spaces ICU puts around the dash and before AM/PM differ between OS versions, so every space
/// is made plain before comparing.
@Suite("WidgetText")
struct WidgetTextTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let en = Locale(identifier: "en_US")
    static let ko = Locale(identifier: "ko_KR")
    static let fr = Locale(identifier: "fr_FR")
    /// Wednesday 2026-10-07 12:00 KST.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    /// A wall-clock time in Seoul.
    static func at(_ month: Int, _ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let components = DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: seoul).date(from: components) ?? .distantPast
    }

    static func evaluation(at start: Date) -> WidgetSnapshot.Evaluation {
        WidgetSnapshot.Evaluation(
            id: 1, projectName: "Philosophers", role: .corrector, beginAt: start,
            endAt: start.addingTimeInterval(1800), hasConflict: false)
    }

    static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{202F}", with: " ").replacingOccurrences(of: "\u{2009}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
    }

    @Test("when an evaluation begins: the weekday within the week, the date from a week on")
    func time() {
        let thursday = Self.evaluation(at: Self.at(10, 8, 14))
        #expect(
            Self.plain(WidgetText.time(of: thursday, now: Self.now, timeZone: Self.seoul, locale: Self.en))
                == "Thu 2:00 PM")
        let korean = Self.plain(WidgetText.time(of: thursday, now: Self.now, timeZone: Self.seoul, locale: Self.ko))
        #expect(korean.contains("목") && korean.contains("2:00"), "\(korean)")
        let french = Self.plain(WidgetText.time(of: thursday, now: Self.now, timeZone: Self.seoul, locale: Self.fr))
        #expect(french.contains("jeu.") && french.contains("14:00"), "\(french)")

        let sixDaysOn = Self.evaluation(at: Self.at(10, 13, 14))
        #expect(
            Self.plain(WidgetText.time(of: sixDaysOn, now: Self.now, timeZone: Self.seoul, locale: Self.en))
                == "Tue 2:00 PM")
        // "Oct 14, 9:30 AM" on iOS 18, "Oct 14 at 9:30 AM" on iOS 26: the date and the time, no weekday.
        let aWeekOn = Self.evaluation(at: Self.at(10, 14, 9, 30))
        let english = Self.plain(WidgetText.time(of: aWeekOn, now: Self.now, timeZone: Self.seoul, locale: Self.en))
        #expect(english.contains("Oct 14") && english.contains("9:30 AM") && !english.contains("Wed"), "\(english)")
        let korean2 = Self.plain(WidgetText.time(of: aWeekOn, now: Self.now, timeZone: Self.seoul, locale: Self.ko))
        #expect(korean2.contains("10월 14일") && korean2.contains("9:30"), "\(korean2)")
    }

    @Test("the day alone over the time alone: the two lines the widget falls back to")
    func dayAndClock() {
        let thursday = Self.evaluation(at: Self.at(10, 8, 14))
        #expect(WidgetText.day(of: thursday, now: Self.now, timeZone: Self.seoul, locale: Self.en) == "Thu")
        #expect(Self.plain(WidgetText.clock(of: thursday, timeZone: Self.seoul, locale: Self.en)) == "2:00 PM")
        #expect(WidgetText.isWithinWeek(thursday, now: Self.now, timeZone: Self.seoul))
        let sixDaysOn = Self.evaluation(at: Self.at(10, 13, 14))
        #expect(WidgetText.day(of: sixDaysOn, now: Self.now, timeZone: Self.seoul, locale: Self.en) == "Tue")
        let aWeekOn = Self.evaluation(at: Self.at(10, 14, 9, 30))
        #expect(!WidgetText.isWithinWeek(aWeekOn, now: Self.now, timeZone: Self.seoul))
        #expect(WidgetText.day(of: aWeekOn, now: Self.now, timeZone: Self.seoul, locale: Self.en) == "Oct 14")
        #expect(Self.plain(WidgetText.clock(of: aWeekOn, timeZone: Self.seoul, locale: Self.en)) == "9:30 AM")
        let koreanDay = WidgetText.day(of: aWeekOn, now: Self.now, timeZone: Self.seoul, locale: Self.ko)
        #expect(koreanDay.contains("10월 14일") && !koreanDay.contains("9:30"), "\(koreanDay)")
        let koreanClock = Self.plain(WidgetText.clock(of: aWeekOn, timeZone: Self.seoul, locale: Self.ko))
        #expect(koreanClock.contains("9:30") && !koreanClock.contains("14일"), "\(koreanClock)")
        let frenchDay = WidgetText.day(of: aWeekOn, now: Self.now, timeZone: Self.seoul, locale: Self.fr)
        #expect(frenchDay.contains("14 oct.") && !frenchDay.contains("09:30"), "\(frenchDay)")
        #expect(WidgetText.clock(of: aWeekOn, timeZone: Self.seoul, locale: Self.fr) == "09:30")
    }

    @Test("a window as a range with its weekday")
    func range() {
        let window = WidgetSnapshot.SlotWindow(beginAt: Self.at(10, 8, 14), endAt: Self.at(10, 8, 16))
        #expect(
            Self.plain(WidgetText.range(of: window, timeZone: Self.seoul, locale: Self.en)) == "Thu, 2:00 – 4:00 PM")
        let korean = Self.plain(WidgetText.range(of: window, timeZone: Self.seoul, locale: Self.ko))
        #expect(korean.contains("목") && korean.contains("2:00") && korean.contains("4:00"), "\(korean)")
        let french = Self.plain(WidgetText.range(of: window, timeZone: Self.seoul, locale: Self.fr))
        #expect(french.contains("jeu.") && french.contains("14:00") && french.contains("16:00"), "\(french)")
        let quarter = WidgetSnapshot.SlotWindow(beginAt: Self.at(10, 8, 14, 15), endAt: Self.at(10, 8, 15, 45))
        #expect(
            Self.plain(WidgetText.range(of: quarter, timeZone: Self.seoul, locale: Self.en)) == "Thu, 2:15 – 3:45 PM")
    }
}
