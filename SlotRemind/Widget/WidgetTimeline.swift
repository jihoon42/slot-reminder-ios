import Foundation

/// What the widget draws at one moment (docs/app-ios.md §4 "위젯", design.md §6): one of its three states, with
/// what that state says.
enum WidgetState: Equatable, Sendable {
    /// Nobody is signed in — there is no snapshot.
    case signedOut
    /// The next evaluation: the first that has not ended, and whether it is under way.
    case evaluation(WidgetSnapshot.Evaluation, isUnderWay: Bool)
    /// No evaluation ahead: how many open slot windows remain in the next two days, and the nearest of them as
    /// what can still be booked of it (`WidgetSnapshot.SlotWindow.remaining`). `next` is nil when `count` is 0.
    case openSlots(count: Int, next: WidgetSnapshot.SlotWindow?)
}

/// The widget's timeline as a pure function of the snapshot and the clock: an entry at every moment the state
/// can change — an evaluation or a window begins or ends — and one at every quarter hour of the wall clock in
/// between, which is also when a window under way loses a chunk. WidgetKit draws the entry whose date has come.
enum WidgetTimeline {
    struct Entry: Equatable, Sendable {
        let date: Date
        let state: WidgetState
    }

    /// Entries between transitions are at most this far apart.
    static let fillInterval: TimeInterval = 15 * 60
    /// How far a timeline reaches. WidgetKit asks for the next one when this one runs out.
    static let horizon: TimeInterval = 24 * 3600

    /// The state at `date`. The evaluations and windows of the snapshot are by start, so the first evaluation that
    /// has not ended is the next one; an evaluation under way is still that until it ends.
    static func state(of snapshot: WidgetSnapshot?, at date: Date, timeZone: TimeZone) -> WidgetState {
        guard let snapshot else { return .signedOut }
        if let evaluation = snapshot.evaluations.first(where: { $0.endAt > date }) {
            return .evaluation(evaluation, isUnderWay: evaluation.beginAt <= date)
        }
        let remaining = snapshot.slotWindows.compactMap { $0.remaining(after: date, in: timeZone) }
        return .openSlots(count: remaining.count, next: remaining.min { $0.beginAt < $1.beginAt })
    }

    /// Every moment the state of `snapshot` can change on its own: the start and the end of each evaluation and
    /// of each window, in order and once each.
    static func transitions(of snapshot: WidgetSnapshot) -> [Date] {
        var moments = Set<Date>()
        for evaluation in snapshot.evaluations {
            moments.insert(evaluation.beginAt)
            moments.insert(evaluation.endAt)
        }
        for window in snapshot.slotWindows {
            moments.insert(window.beginAt)
            moments.insert(window.endAt)
        }
        return moments.sorted()
    }

    /// The entries from `now` to `now + horizon`: one at `now`, one at each transition in that range, and one at
    /// each quarter hour of the wall clock of `timeZone` in between, in order and once each. Without a snapshot a
    /// single signed-out entry, which nothing but the app's next write changes.
    static func entries(snapshot: WidgetSnapshot?, now: Date, timeZone: TimeZone) -> [Entry] {
        guard let snapshot else { return [Entry(date: now, state: .signedOut)] }
        let end = now.addingTimeInterval(horizon)
        var moments: Set<Date> = [now]
        for moment in transitions(of: snapshot) where moment > now && moment <= end {
            moments.insert(moment)
        }
        var quarter = TimeRules.quarterHourCeiling(now, in: timeZone)
        while quarter <= end {
            moments.insert(quarter)
            quarter = quarter.addingTimeInterval(fillInterval)
        }
        return moments.sorted().map { Entry(date: $0, state: state(of: snapshot, at: $0, timeZone: timeZone)) }
    }
}

/// The link a tap on the widget opens (docs/app-ios.md §4 "위젯"): `slotreminder://week`, the Week tab, with the
/// day the shown item is on — `?day=YYYY-MM-DD` in the display zone — so that the tab shows that day's week. The
/// app reads it with `AppLink`; the scheme is the one of the 42 login's callback.
enum WidgetLink {
    static let scheme = "slotreminder"
    static let host = "week"
    static let dayQuery = "day"

    /// The link for `state`: the day of the next evaluation, of the nearest open window, or none.
    static func url(for state: WidgetState, timeZone: TimeZone) -> URL {
        switch state {
        case .signedOut, .openSlots(_, nil):
            url(day: nil, timeZone: timeZone)
        case .evaluation(let evaluation, _):
            url(day: evaluation.beginAt, timeZone: timeZone)
        case .openSlots(_, let window?):
            url(day: window.beginAt, timeZone: timeZone)
        }
    }

    static func url(day: Date?, timeZone: TimeZone) -> URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        if let day {
            components.queryItems = [URLQueryItem(name: dayQuery, value: TimeRules.localDateKey(day, in: timeZone))]
        }
        return components.url ?? URL(filePath: "/")
    }
}
