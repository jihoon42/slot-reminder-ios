import Foundation
import Testing

@testable import SlotRemind

/// The Timetable tab's sections (docs/app-ios.md §4) and the order of a set's classes.
@Suite("TimetableSections")
struct TimetableSectionsTests {
    static func set(_ id: Int64, _ name: String, from: LocalDate, to: LocalDate) -> Timetable {
        Timetable(id: id, name: name, validFrom: from, validTo: to, items: [])
    }

    static func day(_ month: Int, _ day: Int, year: Int = 2026) -> LocalDate {
        LocalDate(year: year, month: month, day: day)
    }

    static let fall = set(1, "Fall", from: day(9, 1), to: day(12, 31))

    static let periodCases: [(LocalDate, TimetablePeriod)] = [
        (day(8, 31), .upcoming), (day(9, 1), .current), (day(10, 7), .current), (day(12, 31), .current),
        (day(1, 1, year: 2027), .past),
    ]

    @Test("a set is in use on both ends of its period, to come before it, over after it", arguments: periodCases)
    func period(today: LocalDate, expected: TimetablePeriod) {
        #expect(TimetableSections.period(of: Self.fall, today: today) == expected)
    }

    @Test("a set that starts and ends on one day is in use that day only")
    func oneDay() {
        let day = Self.set(2, "Exam day", from: Self.day(10, 7), to: Self.day(10, 7))
        #expect(TimetableSections.period(of: day, today: Self.day(10, 6)) == .upcoming)
        #expect(TimetableSections.period(of: day, today: Self.day(10, 7)) == .current)
        #expect(TimetableSections.period(of: day, today: Self.day(10, 8)) == .past)
    }

    @Test("sections come in use, coming up, past; empty ones are left out; sets are ordered inside")
    func sections() {
        let sets = [
            Self.set(3, "Spring", from: Self.day(3, 1), to: Self.day(6, 30)),
            Self.fall,
            Self.set(4, "Last year", from: Self.day(9, 1, year: 2025), to: Self.day(12, 31, year: 2025)),
            Self.set(5, "Gym", from: Self.day(10, 1), to: Self.day(10, 31)),
            Self.set(2, "Winter", from: Self.day(1, 1, year: 2027), to: Self.day(2, 28, year: 2027)),
            Self.set(6, "Summer job", from: Self.day(1, 1, year: 2027), to: Self.day(1, 31, year: 2027)),
        ]
        let sections = TimetableSections.make(sets: sets, today: Self.day(10, 7))
        #expect(sections.map(\.period) == [.current, .upcoming, .past])
        #expect(sections[0].sets.map(\.name) == ["Fall", "Gym"], "in use: by first day")
        #expect(sections[1].sets.map(\.name) == ["Winter", "Summer job"], "coming up: by first day, then id")
        #expect(sections[2].sets.map(\.name) == ["Spring", "Last year"], "past: the one that ended last first")
        #expect(sections.map(\.id) == sections.map(\.period))

        let onlyPast = TimetableSections.make(sets: [sets[2]], today: Self.day(10, 7))
        #expect(onlyPast.map(\.period) == [.past])
        #expect(TimetableSections.make(sets: [], today: Self.day(10, 7)).isEmpty)
    }

    @Test("classes are listed by their first cell of the week, then by id; one without cells comes last")
    func sortedItems() {
        func item(_ id: Int64, _ cells: [(Int, Int)]) -> TimetableItem {
            TimetableItem(
                id: id, timetableID: 1, title: "\(id)", color: nil, location: nil, memo: nil,
                cells: cells.map {
                    TimetableCell(
                        id: 0, time: CellTime(weekday: $0.0, startMinute: $0.1, endMinute: $0.1 + 60), location: nil)
                })
        }
        let items = [
            item(1, [(3, 600)]),  // Wednesday 10:00
            item(2, [(1, 540)]),  // Monday 09:00
            item(3, []),
            item(4, [(5, 900), (1, 480)]),  // Monday 08:00 (its cells not in order)
            item(5, [(1, 540)]),  // Monday 09:00, a higher id
        ]
        #expect(TimetableSections.sortedItems(items).map(\.id) == [4, 2, 5, 1, 3])
    }
}
