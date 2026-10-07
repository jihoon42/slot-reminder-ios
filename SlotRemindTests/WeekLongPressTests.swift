import Foundation
import Testing

@testable import SlotRemind

/// A long press on the grid (docs/app-ios.md §4): the instant and the class cell a pressed spot stands for, and
/// which timetables the dialog offers for that day.
@Suite("Week long press")
struct WeekLongPressTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, in zone: TimeZone = seoul) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: zone).date(from: components) ?? .distantPast
    }

    /// Monday 2026-10-05 in Seoul.
    static let layout = WeekLayout(items: [], weekStart: at(5, 0), timeZone: seoul)

    static let startCases: [(day: Int, minute: Int, expected: Date)] = [
        (6, 795, at(11, 13, 15)),
        (0, 0, at(5, 0)),
        (3, 1_439, at(8, 23, 59)),
        (9, 60, at(11, 1)),  // a day past Sunday is Sunday
    ]

    @Test("a slot begins at its minute of its day, in the layout's zone", arguments: startCases)
    func slotStart(day: Int, minute: Int, expected: Date) {
        #expect(GridSlot(dayIndex: day, minute: minute).start(in: Self.layout) == expected)
    }

    @Test("on the 25-hour day the slot keeps its wall-clock time")
    func slotStartOnTheLongDay() {
        let layout = WeekLayout(items: [], weekStart: Self.at(19, 0, in: Self.paris), timeZone: Self.paris)
        let late = GridSlot(dayIndex: 6, minute: 600).start(in: layout)
        #expect(TimeRules.wallClockMinutes(late, in: Self.paris) == 600, "10:00 on Sunday 25 October")
        #expect(late.timeIntervalSince(layout.days[6].start) == 11 * 3600, "eleven hours after midnight")
        let repeated = GridSlot(dayIndex: 6, minute: 150).start(in: layout)
        #expect(TimeRules.wallClockMinutes(repeated, in: Self.paris) == 150, "02:30, one of the two")
    }

    static let cellCases: [(day: Int, minute: Int, cell: CellTime)] = [
        (6, 795, CellTime(weekday: 7, startMinute: 795, endMinute: 885)),
        (0, 1_400, CellTime(weekday: 1, startMinute: 1_400, endMinute: 1_440)),
        (2, 0, CellTime(weekday: 3, startMinute: 0, endMinute: 90)),
    ]

    @Test("a new class from a slot takes its day and an hour and a half, cut at midnight", arguments: cellCases)
    func classCell(day: Int, minute: Int, cell: CellTime) {
        #expect(GridSlot(dayIndex: day, minute: minute).classCell == cell)
    }

    static func set(_ id: Int64, _ name: String, from: LocalDate, to: LocalDate) -> Timetable {
        Timetable(id: id, name: name, validFrom: from, validTo: to, items: [])
    }

    static let sets = [
        set(1, "Fall", from: LocalDate(year: 2026, month: 9, day: 1), to: LocalDate(year: 2026, month: 12, day: 31)),
        set(2, "One day", from: LocalDate(year: 2026, month: 10, day: 7), to: LocalDate(year: 2026, month: 10, day: 7)),
        set(3, "Winter", from: LocalDate(year: 2026, month: 11, day: 1), to: LocalDate(year: 2026, month: 11, day: 30)),
    ]

    static let applyingCases: [(day: LocalDate, ids: [Int64])] = [
        (LocalDate(year: 2026, month: 10, day: 7), [1, 2]),
        (LocalDate(year: 2026, month: 10, day: 8), [1]),
        (LocalDate(year: 2026, month: 11, day: 1), [1, 3]),
        (LocalDate(year: 2026, month: 12, day: 31), [1]),
        (LocalDate(year: 2027, month: 1, day: 1), []),
        (LocalDate(year: 2026, month: 8, day: 31), []),
    ]

    @Test(
        "the dialog offers the timetables whose period includes the pressed day, both ends included, in list order",
        arguments: applyingCases
    )
    func applyingTimetables(day: LocalDate, ids: [Int64]) {
        #expect(LongPressMenu.timetables(applyingOn: day, in: Self.sets).map(\.id) == ids)
        #expect(LongPressMenu.timetables(applyingOn: day, in: []).isEmpty)
    }
}
