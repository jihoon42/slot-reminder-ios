import Foundation

/// What the home-screen widget draws from, as the app leaves it in the app group container (docs/app-ios.md §4
/// "위젯"): the evaluations ahead, the open slot windows of the next two days and when the agenda they come from
/// was read. The widget reads nothing else — no token, no network — and no snapshot at all means nobody is signed
/// in. Compiled into the app, which writes it, and into the widget, which reads it: nothing here knows the API.
struct WidgetSnapshot: Codable, Equatable, Sendable {
    /// Part of the file name, so a change to what is stored starts from no snapshot.
    static let formatVersion = 1
    /// The widget's `kind`: what the app names when it asks WidgetKit for the timelines again.
    static let widgetKind = "SlotRemindWidget"
    /// How far ahead of the read the open slot windows reach.
    static let slotHorizon: TimeInterval = 48 * 3600
    /// How many evaluations at most: the agenda on hand spans four weeks and a student has a handful in them.
    static let evaluationLimit = 20

    /// A scheduled evaluation, as much of it as the widget says.
    struct Evaluation: Codable, Equatable, Sendable {
        enum Role: String, Codable, Equatable, Sendable {
            /// The user evaluates someone else.
            case corrector
            /// The user is being evaluated.
            case corrected
        }

        let id: Int64
        /// The project's name; nil until the server knows it — the widget then says "Evaluation".
        let projectName: String?
        let role: Role
        let beginAt: Date
        let endAt: Date
        /// The server found a weekly event or an event overlapping it.
        let hasConflict: Bool
    }

    /// An open, unbooked slot window — a run of 15-minute chunks the user opened on the intra.
    struct SlotWindow: Codable, Equatable, Sendable {
        let beginAt: Date
        let endAt: Date

        /// What can still be booked at `now`, as the app shows it (docs/app-ios.md §4): a chunk that has begun
        /// cannot be, so the window starts at the quarter hour at or after `now` on the wall clock of `timeZone`,
        /// and is nil once it ends by then. A window in the future is returned as it is.
        func remaining(after now: Date, in timeZone: TimeZone) -> SlotWindow? {
            let cut = TimeRules.quarterHourCeiling(now, in: timeZone)
            guard endAt > cut else { return nil }
            return beginAt < cut ? SlotWindow(beginAt: cut, endAt: endAt) : self
        }
    }

    /// When the app read the agenda this comes from.
    let refreshedAt: Date
    /// The scheduled evaluations that had not ended at `refreshedAt`, by start, at most `evaluationLimit`.
    let evaluations: [Evaluation]
    /// The open slot windows that had not ended at `refreshedAt` and begin within `slotHorizon` of it, by start.
    let slotWindows: [SlotWindow]

    /// Whether the widget would draw the same from `other`: everything but when the agenda was read.
    func hasSameContent(as other: WidgetSnapshot) -> Bool {
        evaluations == other.evaluations && slotWindows == other.slotWindows
    }
}
