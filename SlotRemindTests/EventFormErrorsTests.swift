import Foundation
import Testing

@testable import SlotRemind

/// Where a failed save is said in the event editor (docs/app-ios.md §4, §5.5): the 400's keys, everything else over
/// the form; and what an edit takes away.
@Suite("Event form errors")
struct EventFormErrorsTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt

    static var draft: EventDraft {
        EventDraft(newFrom: EventDraftTests.at(7, 10), timeZone: seoul)
    }

    static let keyCases: [(String, EventFormErrors.Place, FormIssue)] = [
        ("title", .title, .titleTooLong),
        ("starts_at", .time, .startRejected),
        ("ends_at", .time, .endNotAfterStart),
        ("all_day", .time, .allDayRejected),
        ("location", .location, .locationTooLong),
        ("memo", .memo, .memoTooLong),
        ("color", .color, .colorRejected),
    ]

    @Test("the server's keys go to their fields; the form's own words, not the server's", arguments: keyCases)
    func validationKeys(key: String, place: EventFormErrors.Place, issue: FormIssue) {
        let errors = EventFormErrors(.validation([key: "must …"]))
        #expect(errors.general.isEmpty)
        #expect(errors.firstPlace == place)
        switch place {
        case .title: #expect(errors.title == issue)
        case .time: #expect(errors.time == [issue])
        case .location: #expect(errors.location == issue)
        case .memo: #expect(errors.memo == issue)
        case .color: #expect(errors.color == issue)
        case .general: Issue.record("not a field")
        }
        #expect(issue.message != "must …", "the server's text is not shown")
    }

    @Test("several keys about the times stack under them, in the server's order of keys")
    func timeKeys() {
        let errors = EventFormErrors(.validation(["ends_at": "x", "all_day": "y", "starts_at": "z"]))
        #expect(errors.time == [.allDayRejected, .endNotAfterStart, .startRejected])
        #expect(errors.firstPlace == .time)
    }

    @Test("a key the form has no place for, or no keys at all, is a line over the form; known keys still land")
    func unknownKeys() {
        let unknown = EventFormErrors(.validation(["body": "invalid JSON body"]))
        #expect(unknown.general == [.failure(.validation(["body": "invalid JSON body"]))])
        #expect(unknown.title == nil && unknown.time.isEmpty)

        let mixed = EventFormErrors(.validation(["title": "x", "mystery": "y", "other": "z"]))
        #expect(mixed.title == .titleTooLong)
        #expect(mixed.general.count == 1, "one line, however many strange keys")
        #expect(mixed.firstPlace == .general)

        let empty = EventFormErrors(.validation([:]))
        #expect(empty.general == [.failure(.validation([:]))])
    }

    static let generalCases: [APIFailure] = [.notFound, .network, .serverError, .unexpectedResponse(status: 503)]

    @Test("what is not about a field is a line over the form, in the app's words", arguments: generalCases)
    func generalFailures(failure: APIFailure) {
        let errors = EventFormErrors(failure)
        #expect(errors.general == [.failure(failure)])
        #expect(errors.firstPlace == .general)
        #expect(!errors.isEmpty)
    }

    @Test("a 404 says it was already deleted")
    func alreadyDeleted() {
        #expect(EventFormErrors(.notFound).general.first?.message == "This was already deleted.")
    }

    @Test("the first place is read from the top of the form")
    func firstPlace() {
        var errors = EventFormErrors()
        #expect(errors.firstPlace == nil && errors.isEmpty)
        errors.color = .colorRejected
        #expect(errors.firstPlace == .color)
        errors.memo = .memoTooLong
        #expect(errors.firstPlace == .memo)
        errors.location = .locationTooLong
        #expect(errors.firstPlace == .location)
        errors.time = [.endNotAfterStart]
        #expect(errors.firstPlace == .time)
        errors.title = .titleMissing
        #expect(errors.firstPlace == .title)
        errors.general = [.failure(.network)]
        #expect(errors.firstPlace == .general)
    }

    @Test("an edit takes away what was said about what it touched, and the lines over the form")
    func remaining() {
        let draft = Self.draft
        var errors = EventFormErrors(.validation(["title": "x", "memo": "y", "ends_at": "z", "color": "c"]))
        errors.general = [.failure(.network)]

        var retitled = draft
        retitled.title = "Board games"
        var left = errors.remaining(after: draft, changedTo: retitled)
        #expect(left.title == nil && left.general.isEmpty)
        #expect(left.memo == .memoTooLong && left.time == [.endNotAfterStart] && left.color == .colorRejected)

        var moved = retitled
        moved.moveStart(to: moved.start.addingTimeInterval(900))
        left = left.remaining(after: retitled, changedTo: moved)
        #expect(left.time.isEmpty, "any change of the times")
        #expect(left.memo == .memoTooLong, "untouched")

        var allDay = moved
        allDay.setAllDay(true, timeZone: Self.seoul)
        var again = EventFormErrors(.validation(["all_day": "x"]))
        again = again.remaining(after: moved, changedTo: allDay)
        #expect(again.time.isEmpty, "the switch too")

        var recoloured = allDay
        recoloured.color = .palette(2)
        left = left.remaining(after: allDay, changedTo: recoloured)
        #expect(left.color == nil)

        #expect(left.remaining(after: recoloured, changedTo: recoloured) == left, "no change, nothing taken away")
    }

    @Test("every issue of the event form has words of its own")
    func messages() {
        let issues: [FormIssue] = [
            .titleMissing, .titleTooLong, .memoTooLong, .locationTooLong, .colorRejected, .endNotAfterStart,
            .periodReversed, .startRejected, .allDayRejected,
        ]
        #expect(Set(issues.map(\.message)).count == issues.count)
        #expect(issues.allSatisfy { !$0.message.isEmpty })
    }
}
