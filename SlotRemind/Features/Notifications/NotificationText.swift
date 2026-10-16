import Foundation

/// The notification history's words and symbols (docs/app-ios.md §4, design.md §4.4).
enum NotificationText {
    /// The SF Symbol of each kind (design.md §4.4): reminders take the symbol of what they remind of, a cancelled
    /// or new evaluation the calendar with a badge, a conflict the warning, the digest the morning, an expired
    /// 42 login the same pause as the Week tab's banner, a slot open during an exam the clock with a warning, and
    /// a kind this app does not know a plain bell.
    static func symbolName(_ kind: NotificationItem.Kind?) -> String {
        switch kind {
        case .evaluationCreated: "calendar.badge.plus"
        case .evaluationCancelled: "calendar.badge.minus"
        case .evaluationRescheduled: "clock.arrow.2.circlepath"
        case .evaluationReminder: AgendaItem.Kind.evaluation.symbolName
        case .slotReminder: AgendaItem.Kind.slotWindow.symbolName
        case .conflict: "exclamationmark.triangle"
        case .dailyDigest: "sun.horizon"
        case .intraTokenInvalid: "pause.circle"
        case .examReminder: Exam.symbolName
        case .examConflict: "exclamationmark.triangle"
        case .examSlotOpen: Exam.openSlotSymbolName
        case nil: "bell"
        }
    }

    /// Whether the kind's symbol is drawn in the conflict colour (design.md §4.4): a conflict, and a slot left open
    /// during an exam, which costs an evaluation once it is booked.
    static func isWarning(_ kind: NotificationItem.Kind?) -> Bool {
        switch kind {
        case .conflict, .examConflict, .examSlotOpen: true
        default: false
        }
    }

    /// What a row says about its status; nil for a sent one, which is the usual case and needs no word.
    static func statusName(_ status: NotificationItem.Status) -> String? {
        switch status {
        case .sent:
            nil
        case .pending:
            String(localized: "Scheduled", comment: "Notification history, status: the notification is not due yet")
        case .failed:
            String(
                localized: "Failed", comment: "Notification history, status: the notification could not be delivered")
        case .cancelled:
            String(
                localized: "Cancelled",
                comment: "Notification history, status: withdrawn before it was due (and the evaluation detail status)")
        }
    }

    /// Why a notification's evaluation — or exam, when the route is one — could not be opened: `.notFound` is the
    /// one answer with a meaning of its own here (the history and a tapped push alike).
    static func lookupMessage(_ failure: APIFailure, route: PushRoute? = nil) -> String {
        guard failure == .notFound else { return failure.message }
        if case .exam = route {
            return String(
                localized: "This exam is no longer on the server.",
                comment: "Notification history and Home: the exam a notification is about could not be found")
        }
        return String(
            localized: "This evaluation is no longer on the server.",
            comment: "Notification history: the evaluation a notification is about could not be found")
    }

    /// "4:30 PM": when the notification was, or is, due; the day is the section's.
    static func time(_ date: Date, timeZone: TimeZone, locale: Locale) -> String {
        date.formatted(
            Date.FormatStyle(locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone).hour()
                .minute())
    }
}
