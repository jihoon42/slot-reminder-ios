import Foundation

/// The widget's states with made-up content, for the gallery's placeholder and the previews (design.md §6).
/// Times hang on the hour after `now`, so a preview is always ahead of the clock and at round times.
enum WidgetSamples {
    /// The user evaluates Philosophers in two hours, with nothing overlapping it.
    static func evaluation(now: Date = Date()) -> WidgetState {
        .evaluation(
            WidgetSnapshot.Evaluation(
                id: 1, projectName: "Philosophers", role: .corrector, beginAt: hour(now, offset: 2),
                endAt: hour(now, offset: 2).addingTimeInterval(30 * 60), hasConflict: false),
            isUnderWay: false)
    }

    /// The user's minishell is being evaluated right now, over an event the server found.
    static func evaluationUnderWay(now: Date = Date()) -> WidgetState {
        .evaluation(
            WidgetSnapshot.Evaluation(
                id: 2, projectName: "minishell", role: .corrected, beginAt: now.addingTimeInterval(-10 * 60),
                endAt: now.addingTimeInterval(35 * 60), hasConflict: true),
            isUnderWay: true)
    }

    /// The user's ft_transcendence is evaluated eight days on at half past nine: the line that says a date, which
    /// the widget splits over two lines where it does not fit.
    static func evaluationAWeekOn(now: Date = Date()) -> WidgetState {
        let begin = morning(now, daysOn: 8)
        return .evaluation(
            WidgetSnapshot.Evaluation(
                id: 3, projectName: "ft_transcendence", role: .corrected, beginAt: begin,
                endAt: begin.addingTimeInterval(30 * 60), hasConflict: false),
            isUnderWay: false)
    }

    /// No evaluation; two windows left open, the nearer one in three hours.
    static func openSlots(now: Date = Date()) -> WidgetState {
        .openSlots(
            count: 2,
            next: WidgetSnapshot.SlotWindow(beginAt: hour(now, offset: 3), endAt: hour(now, offset: 5)))
    }

    /// No evaluation and nothing open: the reassuring state (design.md §1.4).
    static let noOpenSlots = WidgetState.openSlots(count: 0, next: nil)

    static let signedOut = WidgetState.signedOut

    /// Half past nine in the morning `daysOn` days after today, in the display zone.
    private static func morning(_ now: Date, daysOn: Int) -> Date {
        let day = TimeRules.day(TimeRules.startOfDay(now, in: .current), offsetBy: daysOn, in: .current)
        return TimeRules.calendar(in: .current).date(bySettingHour: 9, minute: 30, second: 0, of: day) ?? day
    }

    /// The start of the hour `offset` hours after the one `now` is in, in the display zone.
    private static func hour(_ now: Date, offset: Int) -> Date {
        let calendar = TimeRules.calendar(in: .current)
        let components = calendar.dateComponents([.year, .month, .day, .hour], from: now)
        let thisHour = calendar.date(from: components) ?? now
        return calendar.date(byAdding: .hour, value: offset, to: thisHour) ?? now
    }
}
