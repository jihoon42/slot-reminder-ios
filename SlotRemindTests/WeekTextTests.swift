import Foundation
import Testing

@testable import SlotRemind

/// The weekly grid's words (docs/app-ios.md §4, design.md §5): the title, the axis and header labels, what a block
/// says and what VoiceOver reads. The tests run in English (the scheme's test language); spaces are normalised
/// because ICU puts thin and narrow no-break spaces around dashes and before AM/PM, differently from one OS
/// version to the next.
@Suite("WeekText")
struct WeekTextTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt
    static let english = Locale(identifier: "en_US")
    static let korean = Locale(identifier: "ko_KR")
    static let french = Locale(identifier: "fr_FR")

    /// A wall-clock time on a day of October 2026.
    static func at(_ day: Int, _ hour: Int = 0, _ minute: Int = 0, in zone: TimeZone = seoul) -> Date {
        on(2026, 10, day, hour, minute, in: zone)
    }

    /// A wall-clock time on any day.
    static func on(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0, in zone: TimeZone = seoul
    ) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: zone).date(from: components) ?? .distantPast
    }

    /// Every kind of space becomes a plain one.
    static func plain(_ text: String) -> String {
        String(text.map { $0.isWhitespace ? " " : $0 })
    }

    static func evaluation(
        role: Evaluation.Role, project: String?, start: Date, end: Date, conflicts: [ConflictRef] = []
    ) -> AgendaItem {
        .evaluation(
            Evaluation(
                id: 1, role: role, status: .scheduled, beginAt: start, endAt: end, durationSeconds: 1800,
                project: project.map { .init(id: 1, name: $0, slug: $0.lowercased()) }, team: .init(id: 1, name: nil),
                correctorLogin: nil, correctedLogins: [], finalMark: nil, flagName: nil, filledAt: nil,
                cancelledAt: nil, conflicts: conflicts)
        )
    }

    static let conflict = ConflictRef(kind: .classOccurrence, id: 1, title: "x", startsAt: at(5, 9), endsAt: at(5, 10))

    // MARK: - Title

    @Test(
        "the title is Monday to Sunday of the week",
        arguments: [
            (at(5), at(7, 12), "Oct 5 – 11"),  // within a month
            (on(2026, 9, 28), at(7, 12), "Sep 28 – Oct 4"),  // across two months
            (on(2026, 12, 28), at(7, 12), "Dec 28, 2026 – Jan 3, 2027"),  // into another year: both years
            (on(2027, 1, 4), at(7, 12), "Jan 4 – 10, 2027"),  // a week of another year
            (on(2026, 12, 28), on(2027, 1, 1, 12), "Dec 28, 2026 – Jan 3, 2027"),
        ]
    )
    func title(weekStart: Date, now: Date, expected: String) {
        let title = WeekText.title(weekStart: weekStart, timeZone: Self.seoul, now: now, locale: Self.english)
        #expect(Self.plain(title) == expected)
    }

    @Test("the week that ends summer time still ends on its Sunday")
    func titleAcrossDST() {
        let weekStart = Self.at(19, in: Self.paris)
        let title = WeekText.title(
            weekStart: weekStart, timeZone: Self.paris, now: Self.at(20, 9, in: Self.paris),
            locale: Self.english)
        #expect(Self.plain(title) == "Oct 19 – 25")
    }

    @Test("the title is written the way of the language")
    func titleLocalized() {
        let korean = WeekText.title(weekStart: Self.at(5), timeZone: Self.seoul, now: Self.at(7), locale: Self.korean)
        #expect(korean.contains("10월") && korean.contains("5") && korean.contains("11"), "\(korean)")
        #expect(!korean.contains("12"), "\(korean): the range ends on Sunday the 11th")
        let french = WeekText.title(weekStart: Self.at(5), timeZone: Self.seoul, now: Self.at(7), locale: Self.french)
        #expect(french.contains("oct") && french.contains("5") && french.contains("11"), "\(french)")
        let day = french.firstIndex(of: "5") ?? french.endIndex
        let month = french.firstIndex(of: "o") ?? french.startIndex
        #expect(day < month, "\(french): the day comes before the month")
    }

    // MARK: - Axis and header

    @Test(
        "hours on the axis follow the locale's clock, without AM or PM; midnight and the day's end are 12 or 00",
        arguments: [
            ("en_US", 8, "8"), ("en_US", 12, "12"), ("en_US", 14, "2"), ("en_US", 0, "12"), ("en_US", 24, "12"),
            ("fr_FR", 8, "08"), ("fr_FR", 14, "14"), ("fr_FR", 0, "00"), ("fr_FR", 24, "00"),
            ("ko_KR", 9, "9"), ("ko_KR", 14, "2"), ("ko_KR", 0, "12"), ("ko_KR", 24, "12"),
            ("en_GB", 14, "14"), ("en_GB", 0, "00"),
            // The 24-Hour Time switch, as a locale carries it.
            ("en_US@hours=h23", 14, "14"), ("en_US@hours=h23", 0, "00"), ("en_US@hours=h23", 24, "00"),
            ("ko_KR@hours=h23", 9, "09"), ("ko_KR@hours=h23", 0, "00"),
        ]
    )
    func hourLabel(locale: String, hour: Int, expected: String) {
        #expect(WeekText.hourLabel(hour, locale: Locale(identifier: locale)) == expected)
    }

    @Test("a column is headed by its weekday and the day of the month")
    func columnHeader() {
        let monday = Self.at(5)
        #expect(WeekText.weekdayLabel(monday, timeZone: Self.seoul, locale: Self.english) == "Mon")
        #expect(WeekText.weekdayLabel(monday, timeZone: Self.seoul, locale: Self.korean) == "월")
        #expect(WeekText.weekdayLabel(monday, timeZone: Self.seoul, locale: Self.french) == "lun.")
        #expect(WeekText.dayNumber(monday, timeZone: Self.seoul) == 5)
        #expect(WeekText.dayNumber(Self.at(11), timeZone: Self.seoul) == 11)
        // The same instant is still Sunday the 4th in Paris.
        #expect(WeekText.dayNumber(monday, timeZone: Self.paris) == 4)
        #expect(WeekText.weekdayLabel(monday, timeZone: Self.paris, locale: Self.english) == "Sun")
        #expect(WeekText.dayDescription(monday, timeZone: Self.seoul, locale: Self.english) == "Monday, October 5")
    }

    // MARK: - Blocks

    @Test("a block's first line is what it is, the second the role or the place")
    func blockLabels() {
        let lesson = AgendaItem.classOccurrence(
            ClassOccurrence(
                itemID: 1, timetableID: 1, title: "Algorithms", color: nil, location: "A204", startsAt: Self.at(5, 9),
                endsAt: Self.at(5, 10)))
        #expect(WeekText.blockLabel(for: lesson) == .init(title: "Algorithms", subtitle: "A204"))

        let roomless = AgendaItem.classOccurrence(
            ClassOccurrence(
                itemID: 1, timetableID: 1, title: "Algorithms", color: nil, location: "", startsAt: Self.at(5, 9),
                endsAt: Self.at(5, 10)))
        #expect(WeekText.blockLabel(for: roomless) == .init(title: "Algorithms", subtitle: nil))

        let event = AgendaItem.event(
            PersonalEvent(
                id: 1, title: "Study group", startsAt: Self.at(5, 9), endsAt: Self.at(5, 10), isAllDay: false,
                location: "Cluster 2", memo: "bring notes", color: nil))
        #expect(WeekText.blockLabel(for: event) == .init(title: "Study group", subtitle: "Cluster 2"))

        let window = AgendaItem.slotWindow(
            SlotWindow(beginAt: Self.at(5, 9), endAt: Self.at(5, 10), chunkCount: 4, conflicts: []))
        #expect(WeekText.blockLabel(for: window) == .init(title: "Open slot", subtitle: nil))
    }

    @Test("an evaluation shows its project and the role as an abbreviation that fits the column")
    func evaluationLabels() {
        let evaluating = Self.evaluation(
            role: .corrector, project: "Philosophers", start: Self.at(5, 9), end: Self.at(5, 10))
        #expect(WeekText.blockLabel(for: evaluating) == .init(title: "Philosophers", subtitle: "Eval"))
        let defending = Self.evaluation(role: .corrected, project: nil, start: Self.at(5, 9), end: Self.at(5, 10))
        #expect(WeekText.blockLabel(for: defending) == .init(title: "Evaluation", subtitle: "Def"))
        #expect(Evaluation.Role.corrector.localizedName == "Evaluator")
        #expect(Evaluation.Role.corrected.localizedName == "Being evaluated")
        for role in [Evaluation.Role.corrector, .corrected] {
            #expect(role.abbreviation.count <= 7, "design.md §5.2: at most 7 Latin letters")
        }
    }

    // MARK: - Accessibility

    @Test("VoiceOver hears the kind, the title, the time and a conflict")
    func accessibilityLabels() {
        func label(_ item: AgendaItem) -> String {
            Self.plain(WeekText.accessibilityLabel(for: item, timeZone: Self.seoul, locale: Self.english))
        }

        let lesson = AgendaItem.classOccurrence(
            ClassOccurrence(
                itemID: 1, timetableID: 1, title: "Operating systems", color: nil, location: "B101",
                startsAt: Self.at(5, 9), endsAt: Self.at(5, 10, 30)))
        #expect(label(lesson) == "Weekly event, Operating systems, Monday, 9:00 – 10:30 AM")

        let evaluating = Self.evaluation(
            role: .corrector, project: "Philosophers", start: Self.at(5, 9, 30), end: Self.at(5, 10),
            conflicts: [Self.conflict])
        #expect(label(evaluating) == "Evaluation, Philosophers, Evaluator, Monday, 9:30 – 10:00 AM, conflict")

        let defending = Self.evaluation(role: .corrected, project: nil, start: Self.at(8, 14), end: Self.at(8, 14, 45))
        #expect(label(defending) == "Evaluation, Being evaluated, Thursday, 2:00 – 2:45 PM")

        let window = AgendaItem.slotWindow(
            SlotWindow(beginAt: Self.at(6, 15), endAt: Self.at(6, 16), chunkCount: 4, conflicts: [Self.conflict]))
        #expect(label(window) == "Open slot, Tuesday, 3:00 – 4:00 PM, conflict")

        let event = AgendaItem.event(
            PersonalEvent(
                id: 1, title: "Dentist", startsAt: Self.at(6, 11, 30), endsAt: Self.at(6, 12, 30), isAllDay: false,
                location: nil, memo: nil, color: nil))
        #expect(label(event) == "Event, Dentist, Tuesday, 11:30 AM – 12:30 PM")
    }

    @Test("an item that runs past midnight is read with both days")
    func accessibilityAcrossMidnight() {
        let night = AgendaItem.event(
            PersonalEvent(
                id: 1, title: "Night shift", startsAt: Self.at(8, 23), endsAt: Self.at(9, 0, 30), isAllDay: false,
                location: nil, memo: nil, color: nil))
        let label = Self.plain(WeekText.accessibilityLabel(for: night, timeZone: Self.seoul, locale: Self.english))
        // ICU decides how much of each date to repeat ("Thursday 8, 11:00 PM – Friday 9, 12:30 AM" on iOS 27).
        #expect(label.hasPrefix("Event, Night shift, Thursday"), "\(label)")
        #expect(label.contains("11:00 PM – Friday") && label.hasSuffix("12:30 AM"), "\(label)")
    }

    @Test("an all-day event is read with its days and no times")
    func accessibilityAllDay() {
        func label(from start: Date, to end: Date) -> String {
            let item = AgendaItem.event(
                PersonalEvent(
                    id: 1, title: "Hackathon", startsAt: start, endsAt: end, isAllDay: true, location: nil, memo: nil,
                    color: nil))
            return Self.plain(WeekText.accessibilityLabel(for: item, timeZone: Self.seoul, locale: Self.english))
        }
        #expect(label(from: Self.at(9), to: Self.at(10)) == "Event, Hackathon, Friday, October 9")
        #expect(
            label(from: Self.at(9), to: Self.at(11)) == "Event, Hackathon, Friday, October 9 – Saturday, October 10")
    }

    @Test("times are read in the display zone")
    func accessibilityZone() {
        let window = AgendaItem.slotWindow(
            SlotWindow(beginAt: Self.at(6, 15), endAt: Self.at(6, 16), chunkCount: 4, conflicts: []))
        let label = Self.plain(WeekText.accessibilityLabel(for: window, timeZone: Self.paris, locale: Self.english))
        #expect(label == "Open slot, Tuesday, 8:00 – 9:00 AM")
    }
}
