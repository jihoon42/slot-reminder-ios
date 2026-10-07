import Foundation

/// A quarter hour of the grid under a finger (docs/app-ios.md §4): where a long press on an empty spot landed,
/// and what can be added there — an event for an hour, a class for an hour and a half.
struct GridSlot: Equatable, Hashable, Sendable {
    /// How long the placeholder and a new event are, in minutes.
    static let eventMinutes = 60
    /// How long a new class is, in minutes.
    static let classMinutes = 90

    /// 0 = Monday … 6 = Sunday.
    let dayIndex: Int
    /// Wall-clock minutes after local midnight, on the quarter hour.
    let minute: Int

    /// The instant the slot begins, in the layout's zone; what follows it where a clock change skips the time.
    func start(in layout: WeekLayout) -> Date {
        let midnight = layout.days[min(max(dayIndex, 0), 6)].start
        return TimeRules.calendar(in: layout.timeZone)
            .date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: midnight) ?? midnight
    }

    /// The slot as the first cell of a new class: its day of the week, for an hour and a half, cut at midnight.
    var classCell: CellTime {
        CellTime(
            weekday: dayIndex + 1, startMinute: minute,
            endMinute: min(minute + Self.classMinutes, TimeRules.minutesPerDay))
    }
}

/// What the dialog on a pressed spot offers (docs/app-ios.md §4): an event, and a class in a timetable that
/// applies on that day — one button per such timetable, or "Create timetable" when there is none.
struct LongPressMenu: Equatable, Sendable {
    let slot: GridSlot
    /// The instant the slot begins.
    let start: Date
    /// The sets whose period includes the slot's day, in the list's order. Empty: the dialog offers to create one.
    let timetables: [Timetable]

    /// The sets whose period includes `day` — the pressed day, not today — in the order they were listed.
    static func timetables(applyingOn day: LocalDate, in sets: [Timetable]) -> [Timetable] {
        sets.filter { TimetableSections.period(of: $0, today: day) == .current }
    }
}

/// What the user picked in the dialog, or that they closed it.
enum LongPressChoice: Equatable, Sendable {
    case addEvent
    case addClass(Timetable)
    case createTimetable
    case dismissed
}
