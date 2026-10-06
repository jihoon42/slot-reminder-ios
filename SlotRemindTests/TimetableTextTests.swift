import Foundation
import Testing

@testable import SlotRemind

/// The Timetable tab's words (docs/app-ios.md §4): a set's period, a cell's day and times in the three languages,
/// a class's cells on one line. English is compared exactly after the spaces are normalised (ICU puts thin and
/// narrow no-break spaces around dashes and before AM/PM, differently from one OS version to the next); Korean and
/// French are checked for what must be in them.
@Suite("TimetableText")
struct TimetableTextTests {
    static let english = Locale(identifier: "en_US")
    static let korean = Locale(identifier: "ko_KR")
    static let french = Locale(identifier: "fr_FR")

    /// Every kind of space becomes a plain one.
    static func plain(_ text: String) -> String {
        String(text.map { $0.isWhitespace ? " " : $0 })
    }

    static let monday = CellTime(weekday: 1, startMinute: 540, endMinute: 630)
    static let wednesdayAfternoon = CellTime(weekday: 3, startMinute: 780, endMinute: 870)
    static let sundayNight = CellTime(weekday: 7, startMinute: 1_380, endMinute: 1_440)

    // MARK: - Sets

    @Test("a period is its first and last day, with the year")
    func period() {
        let from = LocalDate(year: 2026, month: 9, day: 1)
        #expect(
            Self.plain(
                TimetableText.period(from: from, to: LocalDate(year: 2026, month: 12, day: 31), locale: Self.english))
                == "Sep 1 – Dec 31, 2026")
        #expect(
            Self.plain(
                TimetableText.period(from: from, to: LocalDate(year: 2027, month: 2, day: 28), locale: Self.english))
                == "Sep 1, 2026 – Feb 28, 2027")
        #expect(Self.plain(TimetableText.period(from: from, to: from, locale: Self.english)) == "Sep 1, 2026")
        let korean = TimetableText.period(
            from: from, to: LocalDate(year: 2026, month: 12, day: 31), locale: Self.korean)
        #expect(korean.contains("2026") && korean.contains("9월 1일") && korean.contains("12월 31일"), "\(korean)")
        let french = TimetableText.period(
            from: from, to: LocalDate(year: 2026, month: 12, day: 31), locale: Self.french)
        #expect(french.contains("sept.") && french.contains("déc.") && french.contains("2026"), "\(french)")
        // A last day before the first (the sheet while it is being edited) does not trap.
        #expect(!TimetableText.period(from: from, to: from.adding(days: -3), locale: Self.english).isEmpty)
    }

    @Test("the section names")
    func periodNames() {
        #expect(TimetableText.periodName(.current) == "In use")
        #expect(TimetableText.periodName(.upcoming) == "Coming up")
        #expect(TimetableText.periodName(.past) == "Past")
    }

    // MARK: - Cells

    @Test("a cell is its short day and its times, as the locale writes them")
    func cellSummary() {
        #expect(Self.plain(TimetableText.cellSummary(Self.monday, locale: Self.english)) == "Mon, 9:00 – 10:30 AM")
        #expect(
            Self.plain(TimetableText.cellSummary(Self.wednesdayAfternoon, locale: Self.english))
                == "Wed, 1:00 – 2:30 PM")
        let korean = TimetableText.cellSummary(Self.monday, locale: Self.korean)
        #expect(korean.hasPrefix("월") && korean.contains("오전 9:00") && korean.contains("10:30"), "\(korean)")
        let french = TimetableText.cellSummary(Self.monday, locale: Self.french)
        #expect(french.hasPrefix("lun.") && french.contains("09:00") && french.contains("10:30"), "\(french)")
        let clock24 = TimetableText.cellSummary(Self.wednesdayAfternoon, locale: Locale(identifier: "en_US@hours=h23"))
        #expect(Self.plain(clock24) == "Wed, 13:00 – 14:30", "the 24-Hour Time switch, as a locale carries it")
    }

    @Test("VoiceOver hears the whole day")
    func cellDescription() {
        #expect(
            Self.plain(TimetableText.cellDescription(Self.monday, locale: Self.english)) == "Monday, 9:00 – 10:30 AM")
        #expect(TimetableText.cellDescription(Self.monday, locale: Self.korean).hasPrefix("월요일"))
        #expect(TimetableText.cellDescription(Self.monday, locale: Self.french).hasPrefix("lundi"))
    }

    @Test("a cell that ends at midnight is said with 24:00 as the end of its own day, not as the next day")
    func midnightEnd() {
        let english = Self.plain(TimetableText.cellSummary(Self.sundayNight, locale: Self.english))
        #expect(english.hasPrefix("Sun"), "\(english)")
        #expect(english.contains("11:00 PM") && english.hasSuffix("12:00 AM"), "\(english)")
        #expect(!english.contains("Mon") && !english.contains("7") && !english.contains("8"), "no next day: \(english)")
        let french = TimetableText.cellSummary(Self.sundayNight, locale: Self.french)
        #expect(french.hasPrefix("dim.") && french.contains("23:00") && french.hasSuffix("00:00"), "\(french)")
    }

    @Test("a cell being edited may end before it starts; it is still said, start then end")
    func reversedCell() {
        let reversed = CellTime(weekday: 2, startMinute: 660, endMinute: 600)
        let text = Self.plain(TimetableText.cellSummary(reversed, locale: Self.english))
        #expect(text.hasPrefix("Tue") && text.contains("11:00 AM") && text.hasSuffix("10:00 AM"), "\(text)")
        let empty = CellTime(weekday: 2, startMinute: 600, endMinute: 600)
        #expect(!TimetableText.cellSummary(empty, locale: Self.english).isEmpty)
    }

    @Test("the days of the week from Monday, as the locale's calendar names them")
    func weekdayNames() {
        #expect((1...7).map { TimetableText.weekdayName($0, locale: Self.english) }[0] == "Monday")
        #expect(TimetableText.weekdayName(7, locale: Self.english) == "Sunday")
        #expect(TimetableText.weekdayName(3, locale: Self.korean) == "수요일")
        #expect(TimetableText.weekdayName(5, locale: Self.french) == "vendredi")
        #expect(TimetableText.shortWeekdayName(1, locale: Self.english) == "Mon")
        #expect(TimetableText.shortWeekdayName(7, locale: Self.korean) == "일")
        #expect(TimetableText.shortWeekdayName(6, locale: Self.french) == "sam.")
        #expect(
            TimetableText.weekdayName(0, locale: Self.english) == "Sunday", "0 and 7 are both the calendar's Sunday")
    }

    // MARK: - Classes

    @Test("a class's cells on one line, apart; its location, or the cells' own, once each")
    func classLine() {
        let item = TimetableItem(
            id: 1, timetableID: 1, title: "Operating systems", color: nil, location: "B101", memo: nil,
            cells: [
                TimetableCell(id: 1, time: Self.monday, location: nil),
                TimetableCell(id: 2, time: Self.wednesdayAfternoon, location: "B102"),
                TimetableCell(id: 3, time: Self.sundayNight, location: "B101"),
            ])
        #expect(
            Self.plain(TimetableText.cellsSummary(item, locale: Self.english))
                .hasPrefix("Mon, 9:00 – 10:30 AM · Wed, 1:00 – 2:30 PM · Sun"))
        #expect(TimetableText.locationSummary(item, locale: Self.english) == "B101, B102")

        let roomless = TimetableItem(
            id: 2, timetableID: 1, title: "x", color: nil, location: nil, memo: nil,
            cells: [TimetableCell(id: 1, time: Self.monday, location: "")])
        #expect(TimetableText.locationSummary(roomless, locale: Self.english) == nil)
        #expect(Self.plain(TimetableText.cellsSummary(roomless, locale: Self.english)) == "Mon, 9:00 – 10:30 AM")

        let cellless = TimetableItem(id: 3, timetableID: 1, title: "x", color: nil, location: nil, memo: nil, cells: [])
        #expect(TimetableText.cellsSummary(cellless, locale: Self.english).isEmpty)
    }

    // MARK: - Colours

    @Test("every circle of the colour row has a name, and they differ")
    func colorNames() {
        let names = [nil] + Token.palette.indices.map { Optional($0) }
        let words = names.map(TimetableText.colorName(paletteIndex:))
        #expect(words[0] == "Default")
        #expect(words[1] == "Rose" && words[8] == "Pink")
        #expect(Set(words).count == words.count)
        #expect(TimetableText.colorName(paletteIndex: 8).isEmpty)
    }
}
