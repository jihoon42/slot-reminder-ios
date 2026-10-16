import Foundation

/// The detail sheet's words (docs/app-ios.md §4): when an item is, how long it lasts, what a slot window is made
/// of and where an evaluation stands. Dates and durations go through `FormatStyle` in the display zone, sentences
/// through the String Catalog; nothing is put together by hand (app-ios.md §5.4, §8).
enum DetailText {
    /// "Mon, Oct 5, 4:00 – 4:30 PM" in the display zone; for an all-day event its days, without times.
    static func timeRange(of item: AgendaItem, timeZone: TimeZone, locale: Locale) -> String {
        guard item.isAllDay else {
            return timeRange(from: item.startsAt, to: item.endsAt, timeZone: timeZone, locale: locale)
        }
        // An all-day event ends at the midnight after its last day.
        let lastDay = max(TimeRules.day(item.endsAt, offsetBy: -1, in: timeZone), item.startsAt)
        return style(timeZone: timeZone, locale: locale)
            .weekday(.abbreviated).month(.abbreviated).day()
            .format(item.startsAt..<lastDay)
    }

    /// "Mon, Oct 5, 3:30 – 5:00 PM": a class or event the item overlaps, with its day — it may not be the item's.
    static func timeRange(from start: Date, to end: Date, timeZone: TimeZone, locale: Locale) -> String {
        style(timeZone: timeZone, locale: locale)
            .weekday(.abbreviated).month(.abbreviated).day().hour().minute()
            .format(start..<end)
    }

    private static func style(timeZone: TimeZone, locale: Locale) -> Date.IntervalFormatStyle {
        Date.IntervalFormatStyle(locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone)
    }

    /// "30 min", "1 hr, 30 min": how long an item lasts; whole days for an all-day event.
    static func length(of item: AgendaItem, locale: Locale) -> String {
        let units: Set<Duration.UnitsFormatStyle.Unit> = item.isAllDay ? [.days] : [.hours, .minutes]
        return Duration.seconds(item.endsAt.timeIntervalSince(item.startsAt))
            .formatted(.units(allowed: units, width: .abbreviated).locale(locale))
    }

    /// "3 hr": how long something with a start and an end lasts, in hours and minutes.
    static func length(from start: Date, to end: Date, locale: Locale) -> String {
        Duration.seconds(end.timeIntervalSince(start))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
    }

    /// "4 × 15 min": a slot window as the 15-minute slots it is made of.
    static func chunks(_ count: Int, locale: Locale) -> String {
        let chunk = Duration.seconds(SlotWindow.chunkSeconds)
            .formatted(.units(allowed: [.minutes], width: .abbreviated).locale(locale))
        return String(
            localized: "\(count) × \(chunk)",
            comment: "Slot window detail: how many 15-minute slots the window has, then the length of one (15 min)")
    }

    /// Where an evaluation stands, as the server derives it from 42's `filled_at` and `cancelled_at`.
    static func statusName(_ status: Evaluation.Status) -> String {
        switch status {
        case .scheduled:
            String(localized: "Scheduled", comment: "Evaluation detail, status: it has not taken place yet")
        case .completed:
            String(localized: "Completed", comment: "Evaluation detail, status: the evaluation was filled in")
        case .cancelled:
            String(localized: "Cancelled", comment: "Evaluation detail, status: the evaluation was cancelled")
        }
    }
}
