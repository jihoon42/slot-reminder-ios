import Foundation
import Testing

@testable import SlotRemind

/// The widget's timeline (docs/app-ios.md §4 "위젯") as tables: the state at a moment, the transitions, the
/// quarter-hour fill between them, and the link each state opens.
@Suite("WidgetTimeline")
struct WidgetTimelineTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// Wednesday 2026-10-07 12:00 KST.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    /// `minutes` after `now`.
    static func at(_ minutes: Int) -> Date {
        now.addingTimeInterval(TimeInterval(minutes) * 60)
    }

    static func evaluation(_ id: Int64, from start: Int, to end: Int) -> WidgetSnapshot.Evaluation {
        WidgetSnapshot.Evaluation(
            id: id, projectName: "Project \(id)", role: .corrector, beginAt: at(start), endAt: at(end),
            hasConflict: false)
    }

    static func window(from start: Int, to end: Int) -> WidgetSnapshot.SlotWindow {
        WidgetSnapshot.SlotWindow(beginAt: at(start), endAt: at(end))
    }

    /// Two evaluations (13:00–13:30, 15:00–15:30) and two windows (12:30–14:00, 16:00–17:00).
    static let firstEvaluation = evaluation(1, from: 60, to: 90)
    static let secondEvaluation = evaluation(2, from: 180, to: 210)
    static let earlyWindow = window(from: 30, to: 120)
    static let lateWindow = window(from: 240, to: 300)
    static let full = WidgetSnapshot(
        refreshedAt: now, evaluations: [firstEvaluation, secondEvaluation], slotWindows: [earlyWindow, lateWindow])
    static let slotsOnly = WidgetSnapshot(refreshedAt: now, evaluations: [], slotWindows: [earlyWindow, lateWindow])
    static let empty = WidgetSnapshot(refreshedAt: now, evaluations: [], slotWindows: [])

    /// A row of `stateTable`: the moment in minutes after noon, and the state then.
    struct StateCase: Sendable {
        let name: String
        let snapshot: WidgetSnapshot?
        let minutes: Int
        let expected: WidgetState
    }

    static let evaluationCases: [StateCase] = [
        StateCase(name: "no snapshot", snapshot: nil, minutes: 0, expected: WidgetState.signedOut),
        StateCase(
            name: "before the first evaluation", snapshot: full, minutes: 0,
            expected: WidgetState.evaluation(firstEvaluation, isUnderWay: false)),
        StateCase(
            name: "as it begins", snapshot: full, minutes: 60,
            expected: WidgetState.evaluation(firstEvaluation, isUnderWay: true)),
        StateCase(
            name: "a minute before it ends", snapshot: full, minutes: 89,
            expected: WidgetState.evaluation(firstEvaluation, isUnderWay: true)),
        StateCase(
            name: "as it ends: the next one", snapshot: full, minutes: 90,
            expected: WidgetState.evaluation(secondEvaluation, isUnderWay: false)),
        StateCase(
            name: "after the last: the windows left", snapshot: full, minutes: 210,
            expected: WidgetState.openSlots(count: 1, next: lateWindow)),
    ]

    static let slotCases: [StateCase] = [
        StateCase(
            name: "windows only, both ahead", snapshot: slotsOnly, minutes: 0,
            expected: WidgetState.openSlots(count: 2, next: earlyWindow)),
        StateCase(
            name: "the nearer one under way, cut to the quarter hour", snapshot: slotsOnly, minutes: 37,
            expected: WidgetState.openSlots(count: 2, next: window(from: 45, to: 120))),
        StateCase(
            name: "as the nearer one ends", snapshot: slotsOnly, minutes: 120,
            expected: WidgetState.openSlots(count: 1, next: lateWindow)),
        StateCase(
            name: "after both", snapshot: slotsOnly, minutes: 300, expected: WidgetState.openSlots(count: 0, next: nil)),
        StateCase(
            name: "nothing at all", snapshot: empty, minutes: 0, expected: WidgetState.openSlots(count: 0, next: nil)),
    ]

    static let stateTable: [StateCase] = evaluationCases + slotCases

    @Test("the state at a moment", arguments: stateTable)
    func state(_ row: StateCase) {
        let state = WidgetTimeline.state(of: row.snapshot, at: Self.at(row.minutes), timeZone: Self.seoul)
        #expect(state == row.expected, "\(row.name)")
    }

    @Test("the transitions are every start and end, in order and once")
    func transitions() {
        let fullMoments: [Date] = [30, 60, 90, 120, 180, 210, 240, 300].map(Self.at)
        #expect(WidgetTimeline.transitions(of: Self.full) == fullMoments)
        let shared = WidgetSnapshot(
            refreshedAt: Self.now, evaluations: [Self.evaluation(1, from: 60, to: 120)],
            slotWindows: [Self.window(from: 30, to: 120)])
        let sharedMoments: [Date] = [30, 60, 120].map(Self.at)
        #expect(WidgetTimeline.transitions(of: shared) == sharedMoments)
    }

    @Test("without a snapshot a single signed-out entry at now")
    func signedOutEntries() {
        let timeline = WidgetTimeline.entries(snapshot: nil, now: Self.at(7), timeZone: Self.seoul)
        let expected = [WidgetTimeline.Entry(date: Self.at(7), state: WidgetState.signedOut)]
        #expect(timeline == expected)
    }

    @Test("the entries: now, every transition within a day, every quarter hour between, in order and once")
    func entries() throws {
        // A transition off the quarter hour (16:40–16:47) and one past the day (tomorrow 13:00).
        let oddEvaluation = Self.evaluation(3, from: 280, to: 287)
        let tomorrowEvaluation = Self.evaluation(4, from: 1500, to: 1530)
        let evaluations: [WidgetSnapshot.Evaluation] = [
            Self.firstEvaluation, Self.secondEvaluation, oddEvaluation, tomorrowEvaluation,
        ]
        let snapshot = WidgetSnapshot(
            refreshedAt: Self.now, evaluations: evaluations, slotWindows: Self.full.slotWindows)
        let start = Self.at(7)
        let timeline = WidgetTimeline.entries(snapshot: snapshot, now: start, timeZone: Self.seoul)
        let dates = timeline.map(\.date)

        #expect(dates.first == start)
        #expect(dates == dates.sorted() && Set(dates).count == dates.count, "in order and once")
        #expect(try #require(dates.last) <= start.addingTimeInterval(WidgetTimeline.horizon))
        for (earlier, later) in zip(dates, dates.dropFirst()) {
            #expect(later.timeIntervalSince(earlier) <= WidgetTimeline.fillInterval)
        }
        let transitions: [Date] = [30, 60, 90, 120, 180, 210, 240, 280, 287, 300].map(Self.at)
        #expect(Set(dates).isSuperset(of: transitions), "every transition of the day")
        #expect(!dates.contains(Self.at(1500)), "tomorrow's transition is the next timeline's")
        let quarterHours = dates.filter { $0.timeIntervalSince1970.truncatingRemainder(dividingBy: 900) == 0 }
        #expect(quarterHours.count == 96, "12:15 today to 12:00 tomorrow")
        #expect(dates.count == 99, "now, the 96 quarter hours, and the two transitions off them")

        // The state of an entry is the state at its moment.
        var states: [Date: WidgetState] = [:]
        for entry in timeline {
            states[entry.date] = entry.state
        }
        #expect(states[Self.at(60)] == WidgetState.evaluation(Self.firstEvaluation, isUnderWay: true))
        #expect(states[Self.at(280)] == WidgetState.evaluation(oddEvaluation, isUnderWay: true))
        #expect(states[Self.at(287)] == WidgetState.evaluation(tomorrowEvaluation, isUnderWay: false))
    }

    @Test("a timeline that starts on a quarter hour does not count it twice")
    func entriesOnTheQuarterHour() {
        let timeline = WidgetTimeline.entries(snapshot: Self.empty, now: Self.now, timeZone: Self.seoul)
        #expect(timeline.count == 97)
        #expect(timeline.first?.date == Self.now)
        #expect(timeline.last?.date == Self.at(1440))
    }

    /// Thursday 02:00–02:30 KST: 840 minutes after Wednesday noon.
    static let thursdayEvaluation = evaluation(1, from: 840, to: 870)

    /// (name, state, the link).
    static let linkTable: [(String, WidgetState, String)] = [
        ("signed out", WidgetState.signedOut, "slotreminder://week"),
        (
            "an evaluation on Thursday", WidgetState.evaluation(thursdayEvaluation, isUnderWay: false),
            "slotreminder://week?day=2026-10-08"
        ),
        ("a window today", WidgetState.openSlots(count: 2, next: earlyWindow), "slotreminder://week?day=2026-10-07"),
        ("no window", WidgetState.openSlots(count: 0, next: nil), "slotreminder://week"),
    ]

    @Test("the link a state opens: the Week tab, at the day of what is shown", arguments: linkTable)
    func link(name: String, state: WidgetState, expected: String) {
        #expect(WidgetLink.url(for: state, timeZone: Self.seoul).absoluteString == expected, "\(name)")
    }

    @Test("the widget's link uses the app's scheme and the day in the display zone")
    func linkZone() {
        #expect(WidgetLink.scheme == LoginLink.scheme)
        let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt
        // Thursday 01:00 KST is still Wednesday in Paris.
        let state = WidgetState.openSlots(count: 1, next: Self.window(from: 780, to: 840))
        #expect(WidgetLink.url(for: state, timeZone: Self.seoul).absoluteString == "slotreminder://week?day=2026-10-08")
        #expect(WidgetLink.url(for: state, timeZone: paris).absoluteString == "slotreminder://week?day=2026-10-07")
    }
}
