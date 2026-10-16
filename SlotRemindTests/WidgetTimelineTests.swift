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
    static let full = WidgetSnapshot(
        refreshedAt: now, evaluations: [evaluation(1, from: 60, to: 90), evaluation(2, from: 180, to: 210)],
        slotWindows: [window(from: 30, to: 120), window(from: 240, to: 300)])
    static let slotsOnly = WidgetSnapshot(
        refreshedAt: now, evaluations: [], slotWindows: [window(from: 30, to: 120), window(from: 240, to: 300)])
    static let empty = WidgetSnapshot(refreshedAt: now, evaluations: [], slotWindows: [])

    /// (name, snapshot, the moment in minutes after noon, the state).
    static let stateTable: [(String, WidgetSnapshot?, Int, WidgetState)] = [
        ("no snapshot", nil, 0, .signedOut),
        ("before the first evaluation", full, 0, .evaluation(evaluation(1, from: 60, to: 90), isUnderWay: false)),
        ("as it begins", full, 60, .evaluation(evaluation(1, from: 60, to: 90), isUnderWay: true)),
        ("a minute before it ends", full, 89, .evaluation(evaluation(1, from: 60, to: 90), isUnderWay: true)),
        ("as it ends: the next one", full, 90, .evaluation(evaluation(2, from: 180, to: 210), isUnderWay: false)),
        ("after the last: the windows left", full, 210, .openSlots(count: 1, next: window(from: 240, to: 300))),
        ("windows only, both ahead", slotsOnly, 0, .openSlots(count: 2, next: window(from: 30, to: 120))),
        (
            "the nearer one under way, cut to the quarter hour", slotsOnly, 37,
            .openSlots(count: 2, next: window(from: 45, to: 120))
        ),
        ("as the nearer one ends", slotsOnly, 120, .openSlots(count: 1, next: window(from: 240, to: 300))),
        ("after both", slotsOnly, 300, .openSlots(count: 0, next: nil)),
        ("nothing at all", empty, 0, .openSlots(count: 0, next: nil)),
    ]

    @Test("the state at a moment", arguments: stateTable)
    func state(name: String, snapshot: WidgetSnapshot?, minutes: Int, expected: WidgetState) {
        #expect(WidgetTimeline.state(of: snapshot, at: Self.at(minutes), timeZone: Self.seoul) == expected, "\(name)")
    }

    @Test("the transitions are every start and end, in order and once")
    func transitions() {
        #expect(WidgetTimeline.transitions(of: Self.full) == [30, 60, 90, 120, 180, 210, 240, 300].map(Self.at))
        let shared = WidgetSnapshot(
            refreshedAt: Self.now, evaluations: [Self.evaluation(1, from: 60, to: 120)],
            slotWindows: [Self.window(from: 30, to: 120)])
        #expect(WidgetTimeline.transitions(of: shared) == [30, 60, 120].map(Self.at))
    }

    @Test("without a snapshot a single signed-out entry at now")
    func signedOutEntries() {
        #expect(
            WidgetTimeline.entries(snapshot: nil, now: Self.at(7), timeZone: Self.seoul) == [
                WidgetTimeline.Entry(date: Self.at(7), state: .signedOut)
            ])
    }

    @Test("the entries: now, every transition within a day, every quarter hour between, in order and once")
    func entries() throws {
        // A transition off the quarter hour (16:40–16:47) and one past the day (tomorrow 13:00).
        let snapshot = WidgetSnapshot(
            refreshedAt: Self.now,
            evaluations: Self.full.evaluations + [
                Self.evaluation(3, from: 280, to: 287), Self.evaluation(4, from: 1500, to: 1530),
            ],
            slotWindows: Self.full.slotWindows)
        let start = Self.at(7)
        let timeline = WidgetTimeline.entries(snapshot: snapshot, now: start, timeZone: Self.seoul)
        let dates = timeline.map(\.date)

        #expect(dates.first == start)
        #expect(dates == dates.sorted() && Set(dates).count == dates.count, "in order and once")
        #expect(try #require(dates.last) <= start.addingTimeInterval(WidgetTimeline.horizon))
        for (earlier, later) in zip(dates, dates.dropFirst()) {
            #expect(later.timeIntervalSince(earlier) <= WidgetTimeline.fillInterval)
        }
        let transitions = [30, 60, 90, 120, 180, 210, 240, 280, 287, 300].map(Self.at)
        #expect(Set(dates).isSuperset(of: transitions), "every transition of the day")
        #expect(!dates.contains(Self.at(1500)), "tomorrow's transition is the next timeline's")
        let quarterHours = dates.filter { $0.timeIntervalSince1970.truncatingRemainder(dividingBy: 900) == 0 }
        #expect(quarterHours.count == 96, "12:15 today to 12:00 tomorrow")
        #expect(dates.count == 1 + 96 + 2, "now, the quarter hours, and the two transitions off them")

        // The state of an entry is the state at its moment.
        let states = Dictionary(uniqueKeysWithValues: timeline.map { ($0.date, $0.state) })
        #expect(states[Self.at(60)] == .evaluation(Self.evaluation(1, from: 60, to: 90), isUnderWay: true))
        #expect(states[Self.at(280)] == .evaluation(Self.evaluation(3, from: 280, to: 287), isUnderWay: true))
        #expect(states[Self.at(287)] == .evaluation(Self.evaluation(4, from: 1500, to: 1530), isUnderWay: false))
    }

    @Test("a timeline that starts on a quarter hour does not count it twice")
    func entriesOnTheQuarterHour() {
        let timeline = WidgetTimeline.entries(snapshot: Self.empty, now: Self.now, timeZone: Self.seoul)
        #expect(timeline.count == 97)
        #expect(timeline.first?.date == Self.now)
        #expect(timeline.last?.date == Self.at(24 * 60))
    }

    /// (name, state, the link).
    static let linkTable: [(String, WidgetState, String)] = [
        ("signed out", .signedOut, "slotreminder://week"),
        (
            "an evaluation on Thursday", .evaluation(evaluation(1, from: 14 * 60, to: 14 * 60 + 30), isUnderWay: false),
            "slotreminder://week?day=2026-10-08"
        ),
        ("a window today", .openSlots(count: 2, next: window(from: 30, to: 120)), "slotreminder://week?day=2026-10-07"),
        ("no window", .openSlots(count: 0, next: nil), "slotreminder://week"),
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
        let state = WidgetState.openSlots(count: 1, next: Self.window(from: 13 * 60, to: 13 * 60 + 60))
        #expect(WidgetLink.url(for: state, timeZone: Self.seoul).absoluteString == "slotreminder://week?day=2026-10-08")
        #expect(WidgetLink.url(for: state, timeZone: paris).absoluteString == "slotreminder://week?day=2026-10-07")
    }
}
