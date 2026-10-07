import Foundation
import Testing

@testable import SlotRemind

/// Where a failed save is said in the class editor and the timetable sheet (docs/app-ios.md §4, §5.5): the 409's
/// cell, the 400's keys, everything else over the form; and what an edit takes away.
@Suite("Timetable form errors")
struct TimetableFormErrorsTests {
    /// Two cells: Wednesday and Thursday 10:00–11:30, as the sample's Algorithms with a time added.
    static var draft: TimetableItemDraft {
        var draft = TimetableItemDraft(TimetableItemDraftTests.set.items[1])
        draft.addCell()
        return draft
    }

    static let thursday = CellTime(weekday: 4, startMinute: 600, endMinute: 690)

    // MARK: - 409

    @Test("a 409 goes under every cell with the day and times it names")
    func overlapUnderTheCell() {
        let draft = Self.draft
        let errors = ItemFormErrors(.overlap(Self.thursday), sent: draft)
        #expect(errors.cells == [1: [.overlap]])
        #expect(errors.general.isEmpty)
        #expect(errors.firstPlace(in: draft) == .cell(1))

        var twins = draft
        twins.cells[0].time = Self.thursday
        #expect(ItemFormErrors(.overlap(Self.thursday), sent: twins).cells == [0: [.overlap], 1: [.overlap]])
    }

    @Test("a 409 that names no cell of the form, or no cell at all, is a line over the form")
    func overlapWithoutACell() {
        let draft = Self.draft
        let elsewhere = ItemFormErrors(.overlap(CellTime(weekday: 5, startMinute: 600, endMinute: 690)), sent: draft)
        #expect(elsewhere.general == [.overlap])
        #expect(elsewhere.cells.isEmpty)
        let nameless = ItemFormErrors(.overlap(nil), sent: draft)
        #expect(nameless.general == [.overlap])
        #expect(nameless.firstPlace(in: draft) == .general)
        #expect(FormIssue.overlap.message == APIFailure.overlap(nil).message)
    }

    // MARK: - 400

    static let keyCases: [([String: String], ItemFormErrors.Place, FormIssue)] = [
        (["title": "must be 1 to 200 characters"], .title, .titleTooLong),
        (["memo": "at most 2000 characters"], .memo, .memoTooLong),
        (["color": "must look like #RRGGBB"], .color, .colorRejected),
        (["times": "must have 1 to 14 cells"], .times, .cellCount),
        (["times[1]": "end_minute must be greater than start_minute"], .cell(1), .timeRejected),
        (["times[0].weekday": "must be 1 (Monday) to 7 (Sunday)"], .cell(0), .timeRejected),
        (["times[1].location": "at most 200 characters"], .cell(1), .locationTooLong),
    ]

    @Test(
        "the server's keys go to their fields and cells; the form's own words, not the server's",
        arguments: keyCases
    )
    func validationKeys(details: [String: String], place: ItemFormErrors.Place, issue: FormIssue) {
        let draft = Self.draft
        let errors = ItemFormErrors(.validation(details), sent: draft)
        #expect(errors.general.isEmpty)
        #expect(errors.firstPlace(in: draft) == place)
        switch place {
        case .title: #expect(errors.title == issue)
        case .memo: #expect(errors.memo == issue)
        case .color: #expect(errors.color == issue)
        case .times: #expect(errors.times == issue)
        case .cell(let id): #expect(errors.cells == [id: [issue]])
        case .general: Issue.record("not a field")
        }
        #expect(!issue.message.contains("must"), "the server's text is not shown")
    }

    @Test("the class's location is the one every cell shares, so its key goes under every cell")
    func locationKey() {
        let errors = ItemFormErrors(.validation(["location": "at most 200 characters"]), sent: Self.draft)
        #expect(errors.cells == [0: [.locationTooLong], 1: [.locationTooLong]])
    }

    @Test("a key the form has no place for, or no keys at all, is a line over the form; known keys still land")
    func unknownKeys() {
        let draft = Self.draft
        let unknown = ItemFormErrors(.validation(["body": "invalid JSON body"]), sent: draft)
        #expect(unknown.general == [.failure(.validation(["body": "invalid JSON body"]))])
        #expect(unknown.title == nil && unknown.cells.isEmpty)

        let outOfRange = ItemFormErrors(.validation(["times[7]": "x"]), sent: draft)
        #expect(outOfRange.general.count == 1 && outOfRange.cells.isEmpty)

        let mixed = ItemFormErrors(.validation(["title": "x", "mystery": "y"]), sent: draft)
        #expect(mixed.title == .titleTooLong)
        #expect(mixed.general.count == 1)

        let empty = ItemFormErrors(.validation([:]), sent: draft)
        #expect(empty.general == [.failure(.validation([:]))])
    }

    @Test("the 400 fixture lands on its title and its cells")
    func validationFixture() throws {
        let draft = Self.draft
        let details = ["title": "x", "times[1]": "y", "times[0].location": "z"]
        let errors = ItemFormErrors(.validation(details), sent: draft)
        #expect(errors.title == .titleTooLong)
        #expect(errors.cells == [0: [.locationTooLong], 1: [.timeRejected]])
        #expect(errors.firstPlace(in: draft) == .title)
    }

    static let cellKeyCases: [(String, (Int, String?)?)] = [
        ("times[0]", (0, nil)), ("times[13].location", (13, "location")), ("times[2].weekday", (2, "weekday")),
        ("times[]", nil), ("times[x]", nil), ("times[1", nil), ("times[1].", nil), ("times[-1]", nil),
        ("times", nil), ("time[1]", nil), ("times[1]x", nil),
    ]

    @Test("cell keys are read exactly", arguments: cellKeyCases)
    func cellKeys(key: String, expected: (Int, String?)?) {
        let parsed = ItemFormErrors.cellKey(key)
        #expect(parsed?.index == expected?.0)
        #expect(parsed?.field == expected?.1)
    }

    // MARK: - Other failures

    @Test(
        "what is not about a field is a line over the form, in the app's words",
        arguments: [APIFailure.notFound, .network, .serverError, .unexpectedResponse(status: 503), .rateLimited]
    )
    func generalFailures(failure: APIFailure) {
        let draft = Self.draft
        let errors = ItemFormErrors(failure, sent: draft)
        #expect(errors.general == [.failure(failure)])
        #expect(errors.firstPlace(in: draft) == .general)
        #expect(FormIssue.failure(failure).message == failure.message)
    }

    @Test("a 404 says it was already deleted")
    func alreadyDeleted() {
        #expect(FormIssue.failure(.notFound).message == "This was already deleted.")
    }

    // MARK: - After an edit

    @Test("an edit takes away what was said about what it touched, and the lines over the form")
    func remaining() {
        let draft = Self.draft
        var errors = ItemFormErrors(.validation(["title": "x", "memo": "y", "times[1].location": "z"]), sent: draft)
        errors.general = [.failure(.network)]

        var edited = draft
        edited.title = "Algorithms II"
        var left = errors.remaining(after: draft, changedTo: edited)
        #expect(left.title == nil)
        #expect(left.memo == .memoTooLong)
        #expect(left.general.isEmpty)
        #expect(left.cells == [1: [.locationTooLong]])

        var relocated = edited
        relocated.cells[1].location = "Lab"
        left = left.remaining(after: edited, changedTo: relocated)
        #expect(left.cells.isEmpty)
        #expect(left.memo == .memoTooLong, "untouched")

        #expect(left.remaining(after: relocated, changedTo: relocated) == left, "no change, nothing taken away")
    }

    @Test("a cell's overlap goes with any change of any cell's time, and with the cell itself")
    func overlapClears() {
        let draft = Self.draft
        let errors = ItemFormErrors(.overlap(Self.thursday), sent: draft)

        var otherMoved = draft
        otherMoved.cells[0].time.startMinute = 540
        #expect(errors.remaining(after: draft, changedTo: otherMoved).cells.isEmpty)

        var relocated = draft
        relocated.cells[1].location = "Lab"
        #expect(
            errors.remaining(after: draft, changedTo: relocated).cells == [1: [.overlap]],
            "a room does not move a cell")

        var removed = draft
        removed.removeCell(id: 1)
        #expect(errors.remaining(after: draft, changedTo: removed).cells.isEmpty)

        var added = draft
        added.addCell()
        let left = errors.remaining(after: draft, changedTo: added)
        #expect(left.cells == [1: [.overlap]], "a cell added leaves the others' times as they were")
        #expect(left.times == nil)
    }

    @Test("the count of cells is said again only until a cell is added or removed")
    func timesClears() {
        let draft = Self.draft
        var errors = ItemFormErrors()
        errors.times = .cellCount
        var retitled = draft
        retitled.title = "x"
        #expect(errors.remaining(after: draft, changedTo: retitled).times == .cellCount)
        var added = draft
        added.addCell()
        #expect(errors.remaining(after: draft, changedTo: added).times == nil)
    }

    // MARK: - The timetable sheet

    @Test("the sheet's keys: name and the last day; a date the server could not read is no field's")
    func setErrors() {
        #expect(SetFormErrors(.validation(["name": "x"])).name == .nameTooLong)
        #expect(SetFormErrors(.validation(["valid_to": "x"])).period == .periodReversed)
        let unreadable = SetFormErrors(.validation(["valid_from": "x"]))
        #expect(unreadable.general.count == 1 && unreadable.name == nil && unreadable.period == nil)
        #expect(SetFormErrors(.network).general == [.failure(.network)])
        #expect(SetFormErrors(.notFound).general == [.failure(.notFound)])
        #expect(SetFormErrors().isEmpty)

        let draft = TimetableSetDraft(newFrom: LocalDate(year: 2026, month: 10, day: 7))
        var errors = SetFormErrors(.validation(["name": "x", "valid_to": "y"]))
        errors.general = [.failure(.network)]
        var renamed = draft
        renamed.name = "Fall"
        let left = errors.remaining(after: draft, changedTo: renamed)
        #expect(left.name == nil && left.period == .periodReversed && left.general.isEmpty)
        var moved = renamed
        moved.validTo = moved.validTo.adding(days: 1)
        #expect(left.remaining(after: renamed, changedTo: moved).isEmpty)
    }

    @Test("every issue has words of its own")
    func messages() {
        let issues: [FormIssue] = [
            .nameMissing, .nameTooLong, .periodReversed, .titleMissing, .titleTooLong, .memoTooLong, .locationTooLong,
            .colorRejected, .cellCount, .endNotAfterStart, .timeRejected, .overlap,
        ]
        #expect(Set(issues.map(\.message)).count == issues.count)
        #expect(issues.allSatisfy { !$0.message.isEmpty })
    }
}
