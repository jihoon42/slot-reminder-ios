import Foundation
import Testing

@testable import SlotRemind

/// What is left of an open slot window at a moment (docs/app-ios.md §4): the cut is the quarter hour at or after
/// now on the wall clock, the window keeps what follows it, and the quarter-hour grid holds in the zones that
/// matter — Asia/Seoul, Europe/Paris on the day its clocks go back, Asia/Kathmandu at +05:45.
@Suite("SlotWindow remaining")
struct SlotWindowTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt
    static let kathmandu = TimeZone(identifier: "Asia/Kathmandu") ?? .gmt

    /// A wall-clock time on a day of October 2026. Never a time inside a repeated DST hour.
    static func at(_ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0, in zone: TimeZone = seoul) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute, second: second)
        return TimeRules.calendar(in: zone).date(from: components) ?? .distantPast
    }

    static func conflict(_ title: String, from start: Date, to end: Date) -> ConflictRef {
        ConflictRef(kind: .event, id: nil, title: title, startsAt: start, endsAt: end)
    }

    /// Wednesday 10:00–11:00 KST, four chunks, an event over each half.
    static let window = SlotWindow(
        beginAt: at(7, 10, 0), endAt: at(7, 11, 0), chunkCount: 4,
        conflicts: [
            conflict("first half", from: at(7, 9, 30), to: at(7, 10, 30)),
            conflict("second half", from: at(7, 10, 30), to: at(7, 11, 30)),
        ])

    // MARK: - The cut

    static let ceilingCases: [(hour: Int, minute: Int, second: Int, cutHour: Int, cutMinute: Int)] = [
        (10, 0, 0, 10, 0),  // on the quarter hour: itself
        (10, 0, 1, 10, 15),  // a second past it: the next one
        (10, 7, 0, 10, 15),
        (10, 14, 59, 10, 15),
        (10, 15, 0, 10, 15),
        (10, 59, 30, 11, 0),
        (23, 50, 0, 24, 0),  // into the next day
    ]

    @Test("the cut is the quarter hour at or after now", arguments: ceilingCases)
    func quarterHourCeiling(hour: Int, minute: Int, second: Int, cutHour: Int, cutMinute: Int) {
        let now = Self.at(7, hour, minute, second)
        #expect(TimeRules.quarterHourCeiling(now, in: Self.seoul) == Self.at(7, cutHour, cutMinute))
    }

    @Test("a fraction of a second past the quarter hour is the next one too")
    func quarterHourCeilingNanoseconds() {
        let now = Self.at(7, 10, 0).addingTimeInterval(0.25)
        #expect(TimeRules.quarterHourCeiling(now, in: Self.seoul) == Self.at(7, 10, 15))
    }

    // MARK: - What remains

    /// now → the remaining window's start minute of the hour, its chunks and its conflicts; nil when it is over.
    static let remainingCases:
        [(hour: Int, minute: Int, second: Int, startMinute: Int?, chunks: Int, conflicts: [String])] = [
            (9, 0, 0, 0, 4, ["first half", "second half"]),  // in the future: as it is
            (9, 50, 0, 0, 4, ["first half", "second half"]),  // the cut is 10:00, the window's own start
            (10, 0, 0, 0, 4, ["first half", "second half"]),  // exactly on the start
            (10, 0, 1, 15, 3, ["first half", "second half"]),  // a second in: the first chunk has begun
            (10, 7, 0, 15, 3, ["first half", "second half"]),
            (10, 15, 0, 15, 3, ["first half", "second half"]),
            (10, 31, 0, 45, 1, ["second half"]),  // the first half's event ended by the cut
            (10, 45, 0, 45, 1, ["second half"]),
            (10, 45, 1, nil, 0, []),  // the cut is 11:00: nothing left
            (10, 59, 0, nil, 0, []),
            (11, 0, 0, nil, 0, []),  // exactly on the end
            (12, 0, 0, nil, 0, []),  // long over
        ]

    @Test("a window keeps the chunks from the cut on, and the conflicts that end after it", arguments: remainingCases)
    func remaining(hour: Int, minute: Int, second: Int, startMinute: Int?, chunks: Int, conflicts: [String]) {
        let remaining = Self.window.remaining(after: Self.at(7, hour, minute, second), in: Self.seoul)
        guard let startMinute else {
            #expect(remaining == nil)
            return
        }
        #expect(remaining?.beginAt == Self.at(7, 10, startMinute))
        #expect(remaining?.endAt == Self.window.endAt)
        #expect(remaining?.chunkCount == chunks)
        #expect(remaining?.conflicts.map(\.title) == conflicts)
    }

    @Test("a window in the future is the same window")
    func futureWindowUnchanged() {
        #expect(Self.window.remaining(after: Self.at(6, 10, 7), in: Self.seoul) == Self.window)
        #expect(Self.window.remaining(after: Self.at(7, 9, 59, 59), in: Self.seoul) == Self.window)
    }

    @Test("among agenda items only slot windows are cut; evaluations, classes and events stay whatever the time")
    func agendaItemsRemaining() {
        let now = Self.at(7, 10, 7)
        let pastWindow = AgendaItem.slotWindow(
            SlotWindow(beginAt: Self.at(5, 10, 0), endAt: Self.at(5, 11, 0), chunkCount: 4, conflicts: []))
        let underWay = AgendaItem.slotWindow(Self.window)
        let future = AgendaItem.slotWindow(
            SlotWindow(beginAt: Self.at(9, 10, 0), endAt: Self.at(9, 11, 0), chunkCount: 4, conflicts: []))
        let pastEvaluation = AgendaItem.evaluation(
            Evaluation(
                id: 1, role: .corrector, status: .completed, beginAt: Self.at(5, 9, 0), endAt: Self.at(5, 9, 30),
                durationSeconds: 1800, project: nil, team: .init(id: 1, name: nil), correctorLogin: nil,
                correctedLogins: [], finalMark: 100, flagName: nil, filledAt: nil, cancelledAt: nil, conflicts: []))
        let pastClass = AgendaItem.classOccurrence(
            ClassOccurrence(
                itemID: 2, timetableID: 1, title: "OS", color: nil, location: nil, startsAt: Self.at(6, 9, 0),
                endsAt: Self.at(6, 10, 0)))
        let pastEvent = AgendaItem.event(
            PersonalEvent(
                id: 3, title: "Dentist", startsAt: Self.at(6, 9, 0), endsAt: Self.at(6, 10, 0), isAllDay: false,
                location: nil, memo: nil, color: nil))
        let remaining = AgendaItem.remaining(
            [pastWindow, pastEvaluation, underWay, pastClass, future, pastEvent], after: now, in: Self.seoul)
        #expect(
            remaining.map(\.id) == [
                pastEvaluation.id, "slot_window:\(Int(Self.at(7, 10, 15).timeIntervalSince1970))", pastClass.id,
                future.id, pastEvent.id,
            ], "the order is kept, the past window is gone, the one under way starts at the cut")
        #expect(remaining[1].startsAt == Self.at(7, 10, 15) && remaining[1].endsAt == Self.window.endAt)
    }

    // MARK: - Zones

    /// A window of four chunks from 10:00 on the wall clock of each zone, cut at 10:07: the cut is 10:15 there, a
    /// whole chunk after the start. Kathmandu is 5 h 45 min ahead of UTC, so its quarter hours are not UTC's.
    @Test("the cut lands on the window's chunk grid in every zone", arguments: [seoul, kathmandu, paris])
    func chunkGrid(zone: TimeZone) throws {
        let window = SlotWindow(
            beginAt: Self.at(7, 10, 0, in: zone), endAt: Self.at(7, 11, 0, in: zone), chunkCount: 4, conflicts: [])
        let remaining = try #require(window.remaining(after: Self.at(7, 10, 7, in: zone), in: zone))
        #expect(remaining.beginAt == Self.at(7, 10, 15, in: zone))
        #expect(remaining.beginAt.timeIntervalSince(window.beginAt) == 900)
        #expect(remaining.chunkCount == 3)
        #expect(TimeRules.wallClockMinutes(remaining.beginAt, in: zone) == 615)
    }

    /// Paris, Sunday 2026-10-25: at 03:00 CEST the clocks go back to 02:00 CET, so 02:xx passes twice. A window
    /// from 01:30 CEST through the repeated hour to 02:30 CET (three real hours, twelve chunks) is cut on the
    /// quarter hour either time 02:07 comes round.
    @Test("across the autumn clock change the cut stays on the chunk grid")
    func parisClockChange() throws {
        // 2026-10-24T23:30:00Z is 01:30 CEST; 2026-10-25T02:30:00Z is 03:30 CET.
        let begin = Date(timeIntervalSince1970: 1_792_884_600)
        let window = SlotWindow(
            beginAt: begin, endAt: begin.addingTimeInterval(3 * 3600), chunkCount: 12, conflicts: [])
        // 02:07 CEST, the first pass: 00:07Z.
        let first = try #require(window.remaining(after: begin.addingTimeInterval(37 * 60), in: Self.paris))
        #expect(first.beginAt == begin.addingTimeInterval(45 * 60))
        #expect(first.chunkCount == 9)
        #expect(TimeRules.wallClockMinutes(first.beginAt, in: Self.paris) == 135, "02:15, the first time")
        // 02:07 CET, the second pass: 01:07Z, an hour later.
        let second = try #require(window.remaining(after: begin.addingTimeInterval(97 * 60), in: Self.paris))
        #expect(second.beginAt == begin.addingTimeInterval(105 * 60))
        #expect(second.chunkCount == 5)
        #expect(TimeRules.wallClockMinutes(second.beginAt, in: Self.paris) == 135, "02:15, the second time")
        #expect(second.beginAt.timeIntervalSince(first.beginAt) == 3600)
    }
}
