import Foundation
import Testing

@testable import SlotRemind

/// The event editor's form logic (docs/app-ios.md §4, §5.4) as tables: a timed event's instants in the device's
/// zone, an all-day event's days as the server's midnights — in the server's zone, not the device's — what the
/// all-day switch keeps, and what is checked before a save.
@Suite("EventDraft")
struct EventDraftTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, second: Int = 0, in zone: TimeZone = seoul) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute, second: second)
        return TimeRules.calendar(in: zone).date(from: components) ?? .distantPast
    }

    static func october(_ day: Int) -> LocalDate {
        LocalDate(year: 2026, month: 10, day: day)
    }

    static func event(
        _ title: String = "Dentist", starts: Date, ends: Date, allDay: Bool = false, location: String? = nil,
        memo: String? = nil, color: String? = nil
    ) -> PersonalEvent {
        PersonalEvent(
            id: 201, title: title, startsAt: starts, endsAt: ends, isAllDay: allDay, location: location, memo: memo,
            color: color)
    }

    // MARK: - New and existing events

    @Test("a new event runs an hour from the pressed spot, on that day, with the default outline")
    func newEvent() {
        let draft = EventDraft(newFrom: Self.at(7, 10, 15), timeZone: Self.seoul)
        #expect(draft.title.isEmpty && draft.location.isEmpty && draft.memo.isEmpty)
        #expect(!draft.isAllDay)
        #expect(draft.start == Self.at(7, 10, 15) && draft.end == Self.at(7, 11, 15))
        #expect(draft.firstDay == Self.october(7) && draft.lastDay == Self.october(7))
        #expect(draft.color == .standard)
        let input = draft.input(allDayZone: Self.paris)
        #expect(input.startsAt == Self.at(7, 10, 15) && input.endsAt == Self.at(7, 11, 15), "instants, whatever zone")
        #expect(!input.isAllDay && input.color == nil && input.location == nil && input.memo == nil)
        #expect(draft.localErrors.title == .titleMissing)
    }

    @Test("an existing timed event fills the form and goes back as it came")
    func existingTimed() {
        let event = Self.event(
            starts: Self.at(6, 14, 30), ends: Self.at(6, 16), location: "Clinic", memo: "Check-up", color: "#fbd5dc")
        let draft = EventDraft(event, timeZone: Self.seoul, allDayZone: Self.paris)
        #expect(draft.title == "Dentist" && draft.location == "Clinic" && draft.memo == "Check-up")
        #expect(draft.color == .palette(0), "the stored hex in lower case is still the rose palette entry")
        #expect(draft.firstDay == Self.october(6) && draft.lastDay == Self.october(6))
        #expect(
            draft.input(allDayZone: Self.paris)
                == PersonalEventInput(
                    title: "Dentist", startsAt: event.startsAt, endsAt: event.endsAt, isAllDay: false,
                    location: "Clinic", memo: "Check-up", color: "#FBD5DC"))
        #expect(!draft.differs(from: EventDraft(event, timeZone: Self.seoul, allDayZone: Self.paris)))
    }

    static let allDayReadCases: [(zone: String, starts: Date, ends: Date, first: LocalDate, last: LocalDate)] = [
        ("Asia/Seoul", at(7, 0), at(8, 0), october(7), october(7)),
        // The device is in Seoul, the server in Paris: the days are the server's.
        ("Europe/Paris", at(7, 0, in: paris), at(8, 0, in: paris), october(7), october(7)),
        ("Asia/Seoul", at(9, 0), at(11, 0), october(9), october(10)),
        // The Sunday the clocks go back in Paris: 25 hours, one day.
        ("Europe/Paris", at(25, 0, in: paris), at(26, 0, in: paris), october(25), october(25)),
    ]

    @Test(
        "an all-day event's days are read in the server's zone and sent back as the same midnights",
        arguments: allDayReadCases
    )
    func existingAllDay(zone: String, starts: Date, ends: Date, first: LocalDate, last: LocalDate) throws {
        let serverZone = try #require(TimeZone(identifier: zone))
        let event = Self.event("Hackathon", starts: starts, ends: ends, allDay: true)
        let draft = EventDraft(event, timeZone: Self.seoul, allDayZone: serverZone)
        #expect(draft.isAllDay)
        #expect(draft.firstDay == first && draft.lastDay == last)
        let input = draft.input(allDayZone: serverZone)
        #expect(input.isAllDay && input.startsAt == starts && input.endsAt == ends)
        // Should it become a timed event: 09:00 on the first day to 10:00 on the last, on this device.
        #expect(draft.start == EventDraft.instant(on: first, minute: 540, in: Self.seoul))
        #expect(draft.end == EventDraft.instant(on: last, minute: 600, in: Self.seoul))
    }

    // MARK: - All-day bounds

    static let allDayInputCases: [(zone: String, first: LocalDate, last: LocalDate, starts: Date, ends: Date)] = [
        ("Asia/Seoul", october(7), october(7), at(7, 0), at(8, 0)),
        ("Europe/Paris", october(7), october(7), at(7, 0, in: paris), at(8, 0, in: paris)),
        ("Asia/Seoul", october(9), october(10), at(9, 0), at(11, 0)),
        ("Europe/Paris", october(25), october(25), at(25, 0, in: paris), at(26, 0, in: paris)),
        ("Europe/Paris", october(24), october(26), at(24, 0, in: paris), at(27, 0, in: paris)),
    ]

    @Test(
        "an all-day event is sent as the midnights of its first day and the day after its last, in the server's zone",
        arguments: allDayInputCases
    )
    func allDayInput(zone: String, first: LocalDate, last: LocalDate, starts: Date, ends: Date) throws {
        let serverZone = try #require(TimeZone(identifier: zone))
        var draft = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        draft.title = "Hackathon"
        draft.isAllDay = true
        draft.firstDay = first
        draft.lastDay = last
        let input = draft.input(allDayZone: serverZone)
        #expect(input.isAllDay)
        #expect(input.startsAt == starts && input.endsAt == ends)
        #expect(FakeEventServer.isMidnight(input.startsAt, in: serverZone))
        #expect(FakeEventServer.isMidnight(input.endsAt, in: serverZone))
    }

    @Test("the device's zone has no say in an all-day event: Seoul's midnight is not Paris's")
    func allDayZoneIsTheServers() {
        var draft = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        draft.isAllDay = true
        let seoul = draft.input(allDayZone: Self.seoul)
        let paris = draft.input(allDayZone: Self.paris)
        #expect(seoul.startsAt == Self.at(7, 0) && paris.startsAt == Self.at(7, 0, in: Self.paris))
        #expect(paris.startsAt.timeIntervalSince(seoul.startsAt) == 7 * 3600)
        #expect(!FakeEventServer.isMidnight(seoul.startsAt, in: Self.paris))
    }

    @Test("the 25-hour day is one all-day event of 25 hours")
    func dstDay() {
        var draft = EventDraft(newFrom: Self.at(25, 10, in: Self.paris), timeZone: Self.paris)
        draft.setAllDay(true, timeZone: Self.paris)
        let input = draft.input(allDayZone: Self.paris)
        #expect(input.endsAt.timeIntervalSince(input.startsAt) == 25 * 3600)
    }

    // MARK: - The switch

    @Test("turning all-day on and off keeps the day and the times")
    func switchKeepsDates() {
        let original = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        var draft = original
        draft.setAllDay(true, timeZone: Self.seoul)
        #expect(draft.isAllDay && draft.firstDay == Self.october(7) && draft.lastDay == Self.october(7))
        #expect(draft.differs(from: original))
        draft.setAllDay(false, timeZone: Self.seoul)
        #expect(draft.start == Self.at(7, 10) && draft.end == Self.at(7, 11))
        #expect(!draft.differs(from: original))
        draft.setAllDay(false, timeZone: Self.seoul)
        #expect(draft == original, "turning it off again changes nothing")
    }

    static let lastDayCases: [(end: Date, expected: LocalDate)] = [
        (at(7, 11), october(7)),
        (at(8, 0), october(7)),  // an end at midnight is still the day before
        (at(8, 0, 0, second: 1), october(8)),
        (at(8, 0, 30), october(8)),
        (at(6, 9), october(7)),  // before the first day: never earlier than it
    ]

    @Test("the last day of a timed event is the day of its last moment", arguments: lastDayCases)
    func lastDay(end: Date, expected: LocalDate) {
        #expect(EventDraft.lastDay(ofTimedEventEnding: end, after: Self.october(7), in: Self.seoul) == expected)
    }

    @Test("an event across midnight is two days all-day, and comes back across midnight")
    func midnightCrossing() {
        var draft = EventDraft(newFrom: Self.at(7, 23, 30), timeZone: Self.seoul)
        #expect(draft.end == Self.at(8, 0, 30))
        #expect(draft.lastDay == Self.october(8))
        draft.setAllDay(true, timeZone: Self.seoul)
        #expect(draft.firstDay == Self.october(7) && draft.lastDay == Self.october(8))
        draft.setAllDay(false, timeZone: Self.seoul)
        #expect(draft.start == Self.at(7, 23, 30) && draft.end == Self.at(8, 0, 30))
    }

    @Test("an all-day event turned into a timed one runs 09:00 on its first day to 10:00 on its last")
    func allDayToTimed() {
        let event = Self.event("Hackathon", starts: Self.at(9, 0), ends: Self.at(11, 0), allDay: true)
        var draft = EventDraft(event, timeZone: Self.seoul, allDayZone: Self.seoul)
        draft.setAllDay(false, timeZone: Self.seoul)
        #expect(draft.start == Self.at(9, 9) && draft.end == Self.at(10, 10))
        #expect(draft.differs(from: EventDraft(event, timeZone: Self.seoul, allDayZone: Self.seoul)))
    }

    @Test("days brought together while all-day leave an end an hour after the start when the times come back")
    func daysBroughtTogether() {
        var draft = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        draft.end = Self.at(8, 9)
        draft.setAllDay(true, timeZone: Self.seoul)
        #expect(draft.lastDay == Self.october(8))
        draft.lastDay = Self.october(7)
        draft.setAllDay(false, timeZone: Self.seoul)
        #expect(draft.start == Self.at(7, 10) && draft.end == Self.at(7, 11))
    }

    @Test("the last day follows a first day moved past it; moving the start keeps the length")
    func movingBounds() {
        var draft = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        draft.isAllDay = true
        draft.moveFirstDay(to: Self.october(9))
        #expect(draft.firstDay == Self.october(9) && draft.lastDay == Self.october(9))
        draft.moveFirstDay(to: Self.october(3))
        #expect(draft.lastDay == Self.october(9), "a first day moved back leaves the last day")

        draft.end = Self.at(7, 12, 30)
        draft.moveStart(to: Self.at(9, 8))
        #expect(draft.start == Self.at(9, 8) && draft.end == Self.at(9, 10, 30))
    }

    @Test("what was opened is not a change; only the bounds in use count")
    func changes() {
        let original = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        var draft = original
        draft.firstDay = Self.october(20)
        #expect(!draft.differs(from: original), "hidden while the event is timed")
        draft.end = Self.at(7, 12)
        #expect(draft.differs(from: original))
        draft = original
        draft.isAllDay = true
        draft.start = Self.at(9, 10)
        var other = original
        other.isAllDay = true
        #expect(!draft.differs(from: other), "hidden while the event is all-day")
        draft.memo = "x"
        #expect(draft.differs(from: other))
    }

    // MARK: - Checked before sending

    static let latin200 = String(repeating: "a", count: 200)
    static let hangul200 = String(repeating: "한", count: 200)
    static let flags100 = String(repeating: "🇰🇷", count: 100)
    static let titleCases: [(String, FormIssue?)] = [
        ("", .titleMissing),
        ("   \n", .titleMissing),
        (latin200, nil),
        (" \(latin200) ", nil),
        ("\(latin200)a", .titleTooLong),
        (hangul200, nil),
        ("\(hangul200)한", .titleTooLong),
        (flags100, nil),
        ("\(flags100)🇰🇷", .titleTooLong),
    ]

    @Test(
        "the title is required and bounded, the bound counted in Unicode scalars of the trimmed text",
        arguments: titleCases
    )
    func titleRules(title: String, expected: FormIssue?) {
        var draft = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        draft.title = title
        #expect(draft.localErrors.title == expected)
    }

    @Test("notes and the location are bounded the same way")
    func lengthRules() {
        var draft = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        draft.title = "x"
        draft.memo = String(repeating: "메", count: 2_000)
        draft.location = String(repeating: "장", count: 200)
        #expect(draft.localErrors.isEmpty)
        draft.memo += "모"
        draft.location += "소"
        let errors = draft.localErrors
        #expect(errors.memo == .memoTooLong && errors.location == .locationTooLong)
    }

    static let timeCases: [(start: Date, end: Date, issues: [FormIssue])] = [
        (at(7, 10), at(7, 11), []),
        (at(7, 10), at(8, 10), []),
        (at(7, 10), at(7, 10), [.endNotAfterStart]),
        (at(7, 10), at(7, 9), [.endNotAfterStart]),
        (at(7, 10, 0, second: 30), at(7, 10, 0, second: 45), [.endNotAfterStart]),  // the same minute
        (at(7, 10, 0, second: 30), at(7, 11), []),
    ]

    @Test("a timed event ends after it starts, to the minute", arguments: timeCases)
    func timeRules(start: Date, end: Date, issues: [FormIssue]) {
        var draft = EventDraft(newFrom: start, timeZone: Self.seoul)
        draft.title = "x"
        draft.end = end
        #expect(draft.localErrors.time == issues)
    }

    @Test("an all-day event's last day is not before its first")
    func dayRules() {
        var draft = EventDraft(newFrom: Self.at(7, 10), timeZone: Self.seoul)
        draft.title = "x"
        draft.isAllDay = true
        draft.lastDay = Self.october(7)
        #expect(draft.localErrors.isEmpty)
        draft.lastDay = Self.october(6)
        #expect(draft.localErrors.time == [.periodReversed])
        #expect(draft.localErrors.firstPlace == .time)
    }

    @Test("the input is trimmed as the server trims, empty texts are left out, and seconds are dropped")
    func trimming() {
        var draft = EventDraft(newFrom: Self.at(7, 10, 0, second: 20), timeZone: Self.seoul)
        draft.title = "\u{3000} Board games \n"
        draft.location = " \t"
        draft.memo = " Bring dice "
        draft.color = .palette(7)
        let input = draft.input(allDayZone: Self.seoul)
        #expect(input.title == "Board games")
        #expect(input.location == nil && input.memo == "Bring dice")
        #expect(input.color == "#F4D2EE")
        #expect(input.startsAt == Self.at(7, 10) && input.endsAt == Self.at(7, 11))
        #expect(EventDraft.toTheMinute(Self.at(7, 10, 59, second: 59)) == Self.at(7, 10, 59))
    }

    @Test("a colour outside the palette is kept and sent back as it came")
    func foreignColor() {
        let event = Self.event(starts: Self.at(7, 10), ends: Self.at(7, 11), color: "#123456")
        let draft = EventDraft(event, timeZone: Self.seoul, allDayZone: Self.seoul)
        #expect(draft.color == .other("#123456"))
        #expect(draft.input(allDayZone: Self.seoul).color == "#123456")
    }
}
