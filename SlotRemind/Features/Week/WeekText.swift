import Foundation

/// The weekly grid's words (docs/app-ios.md §4, design.md §5): the title, the labels of the axis and the header,
/// what a block says and how VoiceOver reads it. Dates and times go through `FormatStyle` in the display zone and
/// sentences through the String Catalog; nothing is put together by hand (app-ios.md §5.4, §8).
enum WeekText {
    // MARK: - Title, axis, header

    /// "Oct 5 – 11": Monday to Sunday of the week, with the year when either end is not in this year.
    static func title(weekStart: Date, timeZone: TimeZone, now: Date, locale: Locale) -> String {
        let calendar = TimeRules.calendar(in: timeZone)
        let sunday = TimeRules.day(weekStart, offsetBy: 6, in: timeZone)
        var style = Date.IntervalFormatStyle(locale: locale, calendar: calendar, timeZone: timeZone)
            .month(.abbreviated)
            .day()
        let thisYear = calendar.component(.year, from: now)
        if calendar.component(.year, from: weekStart) != thisYear || calendar.component(.year, from: sunday) != thisYear
        {
            style = style.year()
        }
        return style.format(weekStart..<sunday)
    }

    /// A full hour on the time axis, as the locale counts hours and without AM or PM: "9" and "2" where the clock
    /// has 12 hours, "09" and "14" where it has 24. `hour` may be 24, the end of the day.
    ///
    /// A verbatim pattern rather than `.hour(.defaultDigits(amPM: .omitted))`: built with the iOS 18.5 SDK (CI's
    /// Xcode 16.4) that keeps the day period ("8 AM", "오전 9시") on 12-hour locales, whatever iOS runs the app.
    /// The clock and the padding come from the locale's hour cycle, which for `Locale.current` also follows the
    /// 24-Hour Time switch.
    static func hourLabel(_ hour: Int, locale: Locale) -> String {
        let date = Date(timeIntervalSinceReferenceDate: TimeInterval(hour) * 3600)
        let symbol: Date.FormatStyle.Symbol.VerbatimHour
        switch locale.hourCycle {
        case .oneToTwelve: symbol = .defaultDigits(clock: .twelveHour, hourCycle: .oneBased)
        case .zeroToEleven: symbol = .defaultDigits(clock: .twelveHour, hourCycle: .zeroBased)
        case .oneToTwentyFour: symbol = .twoDigits(clock: .twentyFourHour, hourCycle: .oneBased)
        case .zeroToTwentyThree: symbol = .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)
        @unknown default: symbol = .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)
        }
        let style = Date.VerbatimFormatStyle(
            format: "\(hour: symbol)", locale: locale, timeZone: .gmt, calendar: Calendar(identifier: .gregorian))
        return date.formatted(style)
    }

    /// "Mon": the weekday over a column.
    static func weekdayLabel(_ day: Date, timeZone: TimeZone, locale: Locale) -> String {
        day.formatted(dayStyle(timeZone: timeZone, locale: locale).weekday(.abbreviated))
    }

    /// The day of the month over a column, as a number: it has to fit the 18 pt circle that marks today.
    static func dayNumber(_ day: Date, timeZone: TimeZone) -> Int {
        TimeRules.calendar(in: timeZone).component(.day, from: day)
    }

    /// "Monday, October 5": how VoiceOver reads a column's header.
    static func dayDescription(_ day: Date, timeZone: TimeZone, locale: Locale) -> String {
        day.formatted(dayStyle(timeZone: timeZone, locale: locale).weekday(.wide).month(.wide).day())
    }

    /// "Sunday, Oct 11, 4:00 PM": the spot a long press is on, as the dialog's title and VoiceOver's name for it.
    static func slotDescription(_ start: Date, timeZone: TimeZone, locale: Locale) -> String {
        start.formatted(
            dayStyle(timeZone: timeZone, locale: locale).weekday(.wide).month(.abbreviated).day().hour().minute())
    }

    private static func dayStyle(timeZone: TimeZone, locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone)
    }

    // MARK: - Blocks

    /// The two lines of a block (design.md §4.2): what it is, and the role or the place.
    struct BlockLabel: Equatable, Sendable {
        let title: String
        /// nil when there is nothing to add; the title may then use the second line.
        let subtitle: String?
    }

    static func blockLabel(for item: AgendaItem) -> BlockLabel {
        switch item {
        case .classOccurrence(let occurrence):
            BlockLabel(title: item.displayTitle, subtitle: nonEmpty(occurrence.location))
        case .event(let event):
            BlockLabel(title: item.displayTitle, subtitle: nonEmpty(event.location))
        case .evaluation(let evaluation):
            BlockLabel(title: item.displayTitle, subtitle: evaluation.role.abbreviation)
        case .slotWindow:
            BlockLabel(title: item.displayTitle, subtitle: nil)
        }
    }

    private static func nonEmpty(_ text: String?) -> String? {
        text.flatMap { $0.isEmpty ? nil : $0 }
    }

    // MARK: - Accessibility

    /// What VoiceOver says for a block or an all-day chip: the kind, the title (with the role for an evaluation),
    /// when it is, and whether the server found it overlapping a class or event.
    static func accessibilityLabel(for item: AgendaItem, timeZone: TimeZone, locale: Locale) -> String {
        let what: String
        switch item {
        case .classOccurrence(let occurrence):
            what = String(
                localized: "Weekly event, \(occurrence.title)",
                comment: "VoiceOver, grid block: a weekly event (timetable item) and its title")
        case .event(let event):
            what = String(
                localized: "Event, \(event.title)", comment: "VoiceOver, grid block: a personal event and its title")
        case .evaluation(let evaluation):
            let role = evaluation.role.localizedName
            if let project = evaluation.project {
                what = String(
                    localized: "Evaluation, \(project.name), \(role)",
                    comment: "VoiceOver, grid block: an evaluation, its project and the user's role")
            } else {
                what = String(
                    localized: "Evaluation, \(role)",
                    comment: "VoiceOver, grid block: an evaluation whose project is not known yet, and the user's role")
            }
        case .slotWindow:
            what = item.displayTitle
        }
        let when = timeRange(of: item, timeZone: timeZone, locale: locale)
        if item.hasConflict {
            return String(
                localized: "\(what), \(when), conflict",
                comment: "VoiceOver, grid block that overlaps a class or event: what it is, when, and the word conflict"
            )
        }
        return String(localized: "\(what), \(when)", comment: "VoiceOver, grid block: what it is, then when")
    }

    /// "Monday, 9:30 – 10:00 AM" in the display zone; for an all-day event its days, without times.
    static func timeRange(of item: AgendaItem, timeZone: TimeZone, locale: Locale) -> String {
        let style = Date.IntervalFormatStyle(
            locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone)
        if item.isAllDay {
            // An all-day event ends at the midnight after its last day.
            let lastDay = max(TimeRules.day(item.endsAt, offsetBy: -1, in: timeZone), item.startsAt)
            return style.weekday(.wide).month(.wide).day().format(item.startsAt..<lastDay)
        }
        return style.weekday(.wide).hour().minute().format(item.startsAt..<item.endsAt)
    }
}
