import Foundation

/// The Timetable tab's words (docs/app-ios.md §4): a set's period, a cell's day and times, a class's cells on one
/// line, the names of the days and of the colours. Dates and times go through `FormatStyle` and sentences through
/// the String Catalog; nothing is put together by hand (app-ios.md §5.4, §8).
///
/// A cell is a day of the week and minutes after midnight, not an instant, so it is formatted in GMT on a week that
/// starts on a Monday — the week of the reference date. No zone of the device is involved.
enum TimetableText {
    private static let calendar = TimeRules.calendar(in: .gmt)

    // MARK: - Sets

    /// "Sep 1 – Dec 31, 2026": the first and the last day a set applies on.
    static func period(from first: LocalDate, to last: LocalDate, locale: Locale) -> String {
        let start = first.startOfDay(in: .gmt)
        let end = max(start, last.startOfDay(in: .gmt))
        return Date.IntervalFormatStyle(
            date: .abbreviated, time: .omitted, locale: locale, calendar: calendar, timeZone: .gmt
        )
        .format(start..<end)
    }

    static func periodName(_ period: TimetablePeriod) -> String {
        switch period {
        case .current:
            String(localized: "In use", comment: "Timetable list, section header: sets whose period includes today")
        case .upcoming:
            String(localized: "Coming up", comment: "Timetable list, section header: sets that start after today")
        case .past:
            String(localized: "Past", comment: "Timetable list, section header: sets that ended before today")
        }
    }

    // MARK: - Cells

    /// "Mon, 9:00 – 10:30 AM": a cell on a line of the class list.
    static func cellSummary(_ time: CellTime, locale: Locale) -> String {
        describe(time, weekday: .abbreviated, locale: locale)
    }

    /// "Monday, 9:00 – 10:30 AM": how VoiceOver reads a cell of the editor.
    static func cellDescription(_ time: CellTime, locale: Locale) -> String {
        describe(time, weekday: .wide, locale: locale)
    }

    private static func describe(_ time: CellTime, weekday: Date.FormatStyle.Symbol.Weekday, locale: Locale) -> String {
        let start = instant(weekday: time.weekday, minute: time.startMinute)
        if time.startMinute < time.endMinute, time.endMinute < TimeRules.minutesPerDay {
            return Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: .gmt)
                .weekday(weekday).hour().minute()
                .format(start..<instant(weekday: time.weekday, minute: time.endMinute))
        }
        // An end at 24:00 is the next day to an interval style, which then writes both dates out; and a cell
        // being edited may end before it starts, which is no interval at all. The two times are said one by one.
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: .gmt)
        let from = start.formatted(style.weekday(weekday).hour().minute())
        let to = instant(weekday: time.weekday, minute: time.endMinute % TimeRules.minutesPerDay)
            .formatted(style.hour().minute())
        return String(
            localized: "\(from) – \(to)",
            comment: "A weekly time that ends at midnight: the day with the start time, then the end time")
    }

    /// A moment of the reference week — 2001-01-01 was a Monday — at `minute` of the ISO `weekday`, in GMT.
    private static func instant(weekday: Int, minute: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval((weekday - 1) * TimeRules.minutesPerDay + minute) * 60)
    }

    /// "Monday" … "Sunday" for the ISO weekdays 1…7, as the locale's calendar names them standing alone: the day
    /// menu of a cell.
    static func weekdayName(_ weekday: Int, locale: Locale) -> String {
        symbol(for: weekday, in: localizedCalendar(locale).standaloneWeekdaySymbols)
    }

    /// "Mon" … "Sun": what the closed day menu shows.
    static func shortWeekdayName(_ weekday: Int, locale: Locale) -> String {
        symbol(for: weekday, in: localizedCalendar(locale).shortStandaloneWeekdaySymbols)
    }

    private static func localizedCalendar(_ locale: Locale) -> Calendar {
        var calendar = calendar
        calendar.locale = locale
        return calendar
    }

    /// The calendar's symbols start on Sunday; ISO weekday 7 is that Sunday.
    private static func symbol(for weekday: Int, in symbols: [String]) -> String {
        let index = weekday % 7
        return symbols.indices.contains(index) ? symbols[index] : ""
    }

    // MARK: - Classes

    /// "Mon, 9:00 – 10:30 AM · Wed, 1:00 – 2:30 PM": every cell of a class, in the server's order.
    static func cellsSummary(_ item: TimetableItem, locale: Locale) -> String {
        let cells = item.cells.map { cellSummary($0.time, locale: locale) }
        guard var summary = cells.first else { return "" }
        for cell in cells.dropFirst() {
            summary = String(
                localized: "\(summary) · \(cell)",
                comment: "Two things on one line, apart: the times of a class, or parts of an Upcoming row")
        }
        return summary
    }

    /// Where a class takes place: its location, or its cells' own in the order of the cells; nil when it has none.
    static func locationSummary(_ item: TimetableItem, locale: Locale) -> String? {
        var seen = Set<String>()
        let places = item.cells
            .compactMap { $0.location ?? item.location }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
        return places.isEmpty ? nil : places.formatted(.list(type: .and, width: .narrow).locale(locale))
    }

    // MARK: - Colours

    /// What VoiceOver calls a circle of the colour row: the default fill for nil, otherwise the palette colour in
    /// the order of docs/design.md §4.1.
    static func colorName(paletteIndex: Int?) -> String {
        switch paletteIndex {
        case nil: String(localized: "Default", comment: "Color name for VoiceOver: no color, the default gray")
        case 0: String(localized: "Rose", comment: "Color name for VoiceOver: a pale pinkish red")
        case 1: String(localized: "Orange", comment: "Color name for VoiceOver")
        case 2: String(localized: "Amber", comment: "Color name for VoiceOver: a pale yellow")
        case 3: String(localized: "Lime", comment: "Color name for VoiceOver: a pale yellowish green")
        case 4: String(localized: "Green", comment: "Color name for VoiceOver")
        case 5: String(localized: "Teal", comment: "Color name for VoiceOver: a pale bluish green")
        case 6: String(localized: "Sky", comment: "Color name for VoiceOver: a pale blue")
        case 7: String(localized: "Pink", comment: "Color name for VoiceOver: a pale purplish pink")
        default: ""
        }
    }
}
