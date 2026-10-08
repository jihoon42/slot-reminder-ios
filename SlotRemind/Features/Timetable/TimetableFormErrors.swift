import Foundation

/// One thing wrong with a timetable or event form, said in the app's own words (docs/app-ios.md §5.5): a 400's
/// `details` only tell which field it is about, and the server's text never reaches the screen.
enum FormIssue: Equatable, Hashable, Sendable {
    case nameMissing
    case nameTooLong
    /// The period's last day is before its first; an all-day event's too.
    case periodReversed
    case titleMissing
    case titleTooLong
    case memoTooLong
    case locationTooLong
    case colorRejected
    /// Not one to fourteen cells.
    case cellCount
    case endNotAfterStart
    /// The server refused the cell's day or times.
    case timeRejected
    /// The server refused an event's start.
    case startRejected
    /// The server refused an all-day event's bounds: they were not midnights in the zone it keeps for the user.
    case allDayRejected
    /// 409: the cell overlaps another cell of the same timetable.
    case overlap
    /// Anything that is not about one field: what was edited is gone (404), no network, a 5xx, a 400 that names a
    /// field the form does not have.
    case failure(APIFailure)

    var message: String {
        switch self {
        case .nameMissing:
            String(localized: "Enter a name.", comment: "Timetable sheet, under the name field: it is empty")
        case .nameTooLong:
            String(localized: "The name is too long.", comment: "Timetable sheet, under the name field")
        case .periodReversed:
            String(
                localized: "The last day cannot be before the first day.",
                comment: "Timetable sheet, under the two dates of the period")
        case .titleMissing:
            String(localized: "Enter a title.", comment: "Class editor, under the title field: it is empty")
        case .titleTooLong:
            String(localized: "The title is too long.", comment: "Class editor, under the title field")
        case .memoTooLong:
            String(localized: "The notes are too long.", comment: "Class editor, under the notes field")
        case .locationTooLong:
            String(localized: "The location is too long.", comment: "Class editor, under the location of a time")
        case .colorRejected:
            String(
                localized: "This color could not be saved.",
                comment: "Class editor, under the colors: the server refused the color")
        case .cellCount:
            String(
                localized: "A weekly event has 1 to 14 times.",
                comment: "Class editor, under the times: there are none, or more than the server takes")
        case .endNotAfterStart:
            String(
                localized: "The end time must be after the start time.",
                comment: "Class editor, under a time whose end is not after its start")
        case .timeRejected:
            String(
                localized: "This time is not valid.",
                comment: "Class editor, under a time the server refused")
        case .startRejected:
            String(
                localized: "This start time is not valid.",
                comment: "Event editor, under the times: the server refused the start")
        case .allDayRejected:
            String(
                localized: "The all-day dates could not be saved.",
                comment: "Event editor, under the times: the server refused the bounds of an all-day event")
        case .overlap:
            APIFailure.overlap(nil).message
        case .failure(let failure):
            failure.message
        }
    }
}

/// What is wrong with the class editor's form, by where it is said (docs/app-ios.md §4): under a field, under a
/// cell, or in a line over the form when it belongs to no field.
struct ItemFormErrors: Equatable, Sendable {
    /// Lines over the form.
    var general: [FormIssue] = []
    var title: FormIssue?
    var memo: FormIssue?
    var color: FormIssue?
    /// About the cells as a whole: how many there are.
    var times: FormIssue?
    /// Under a cell, by the id of the draft's cell.
    var cells: [Int: [FormIssue]] = [:]

    init() {}

    var isEmpty: Bool {
        general.isEmpty && title == nil && memo == nil && color == nil && times == nil && cells.isEmpty
    }

    /// Where a save that failed is said, for the draft that was sent.
    ///
    /// A 409 goes under every cell that has the day and the times the server names — the cell it could not place;
    /// two cells of this class that overlap each other are the same 409. A 400 goes under the fields its `details`
    /// name: the keys are the server's (`timetables.go`), and `times[i]` counts the cells in the order they were
    /// sent, which is the form's. Whatever names no place in the form is a line over it.
    init(_ failure: APIFailure, sent draft: TimetableItemDraft) {
        switch failure {
        case .overlap(let time):
            let matching = draft.cells.filter { $0.time == time }
            if matching.isEmpty {
                general = [.overlap]
            } else {
                for cell in matching {
                    cells[cell.id] = [.overlap]
                }
            }
        case .validation(let details):
            var isPlaced = !details.isEmpty
            for key in details.keys.sorted() {
                let hasPlace = place(key, in: draft)
                isPlaced = isPlaced && hasPlace
            }
            if !isPlaced {
                general = [.failure(failure)]
            }
        default:
            general = [.failure(failure)]
        }
    }

    /// Puts the issue of one `details` key where it belongs; false when the form has no place for the key.
    private mutating func place(_ key: String, in draft: TimetableItemDraft) -> Bool {
        switch key {
        case "title":
            // An empty title is caught before sending, so what the server refuses is its length.
            title = .titleTooLong
        case "memo":
            memo = .memoTooLong
        case "color":
            color = .colorRejected
        case "location":
            // The class's own location is the one every cell has.
            for cell in draft.cells {
                cells[cell.id, default: []].append(.locationTooLong)
            }
        case "times":
            times = .cellCount
        default:
            guard let (index, field) = Self.cellKey(key), draft.cells.indices.contains(index) else { return false }
            switch field {
            case nil, "weekday": cells[draft.cells[index].id, default: []].append(.timeRejected)
            case "location": cells[draft.cells[index].id, default: []].append(.locationTooLong)
            default: return false
            }
        }
        return true
    }

    /// `times[3]` is cell 3; `times[3].location` is its location. nil for any other key.
    static func cellKey(_ key: String) -> (index: Int, field: String?)? {
        let prefix = "times["
        guard key.hasPrefix(prefix), let close = key.firstIndex(of: "]") else { return nil }
        let digits = key[key.index(key.startIndex, offsetBy: prefix.count)..<close]
        guard !digits.isEmpty, digits.allSatisfy({ $0.isASCII && $0.isNumber }), let index = Int(digits) else {
            return nil
        }
        let rest = key[key.index(after: close)...]
        if rest.isEmpty { return (index, nil) }
        guard rest.hasPrefix("."), rest.count > 1 else { return nil }
        return (index, String(rest.dropFirst()))
    }

    /// A part of the form something can be said at.
    enum Place: Hashable, Sendable {
        /// The lines over the form.
        case general
        case title
        case memo
        case color
        /// The cell with this id in the draft.
        case cell(Int)
        /// Under the cells.
        case times
    }

    /// The first place, from the top of the form, where something is said: where the form scrolls to when a save
    /// fails, since the line may be off the screen. nil when nothing is wrong.
    func firstPlace(in draft: TimetableItemDraft) -> Place? {
        if !general.isEmpty { return .general }
        if title != nil { return .title }
        if memo != nil { return .memo }
        if color != nil { return .color }
        if let cell = draft.cells.first(where: { cells[$0.id] != nil }) { return .cell(cell.id) }
        if times != nil { return .times }
        return nil
    }

    /// What still stands once the form has gone from `old` to `new`: an edit takes away what was said about the
    /// field it touched, and every line over the form. A cell's overlap goes when any cell's time changes or a cell
    /// is removed — the cell it overlapped may be the one that moved or went — but not when a cell is added.
    func remaining(after old: TimetableItemDraft, changedTo new: TimetableItemDraft) -> ItemFormErrors {
        guard old != new else { return self }
        var errors = self
        errors.general = []
        if old.title != new.title { errors.title = nil }
        if old.memo != new.memo { errors.memo = nil }
        if old.color != new.color { errors.color = nil }
        if old.cells.count != new.cells.count { errors.times = nil }

        let before = Dictionary(uniqueKeysWithValues: old.cells.map { ($0.id, $0) })
        let after = Dictionary(uniqueKeysWithValues: new.cells.map { ($0.id, $0) })
        let timesMoved = old.cells.contains { cell in after[cell.id]?.time != cell.time }
        errors.cells = [:]
        for cell in new.cells {
            guard var issues = cells[cell.id], let was = before[cell.id] else { continue }
            if was.time != cell.time {
                issues.removeAll { $0 == .endNotAfterStart || $0 == .timeRejected }
            }
            if was.location != cell.location {
                issues.removeAll { $0 == .locationTooLong }
            }
            if timesMoved {
                issues.removeAll { $0 == .overlap }
            }
            if !issues.isEmpty {
                errors.cells[cell.id] = issues
            }
        }
        return errors
    }
}

/// What is wrong with the timetable sheet's form: under the name, under the dates, or in a line over the form.
struct SetFormErrors: Equatable, Sendable {
    var general: [FormIssue] = []
    var name: FormIssue?
    var period: FormIssue?

    init() {}

    var isEmpty: Bool {
        general.isEmpty && name == nil && period == nil
    }

    /// Where a save that failed is said. The server names `name` (empty is caught before sending, so: too long)
    /// and `valid_to` (before `valid_from`); `valid_from` means a date it could not read, which is no field's
    /// fault.
    init(_ failure: APIFailure) {
        guard case .validation(let details) = failure, !details.isEmpty else {
            general = [.failure(failure)]
            return
        }
        for key in details.keys.sorted() {
            switch key {
            case "name": name = .nameTooLong
            case "valid_to": period = .periodReversed
            default: general = [.failure(failure)]
            }
        }
    }

    /// What still stands once the form has gone from `old` to `new`, as for the class editor's.
    func remaining(after old: TimetableSetDraft, changedTo new: TimetableSetDraft) -> SetFormErrors {
        guard old != new else { return self }
        var errors = self
        errors.general = []
        if old.name != new.name { errors.name = nil }
        if old.validFrom != new.validFrom || old.validTo != new.validTo { errors.period = nil }
        return errors
    }
}
