import Foundation

/// The widget's times (design.md §4.2): what `FormatStyle` makes of them in the display zone. The sentences around
/// them are the widget's own, in its String Catalog; nothing is put together by hand (docs/app-ios.md §5.4, §8).
enum WidgetText {
    /// How far ahead a weekday alone names the day. From a week on the date is said: next Thursday is not "Thu".
    static let weekdayDays = 7

    /// When an evaluation begins: "Thu 2:00 PM" within the week, "Oct 23, 2:00 PM" beyond it.
    static func time(of evaluation: WidgetSnapshot.Evaluation, now: Date, timeZone: TimeZone, locale: Locale)
        -> String
    {
        let style = Date.FormatStyle(locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone)
        let today = TimeRules.startOfDay(now, in: timeZone)
        let weekAhead = TimeRules.day(today, offsetBy: weekdayDays, in: timeZone)
        if evaluation.beginAt < weekAhead {
            return evaluation.beginAt.formatted(style.weekday(.abbreviated).hour().minute())
        }
        return evaluation.beginAt.formatted(style.month(.abbreviated).day().hour().minute())
    }

    /// An open window as a range: "Thu, 2:00 – 4:00 PM". Windows are within two days, so the weekday says it all.
    static func range(of window: WidgetSnapshot.SlotWindow, timeZone: TimeZone, locale: Locale) -> String {
        Date.IntervalFormatStyle(locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone)
            .weekday(.abbreviated).hour().minute()
            .format(window.beginAt..<window.endAt)
    }
}
