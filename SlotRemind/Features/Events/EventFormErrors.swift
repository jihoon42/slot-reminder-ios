import Foundation

/// What is wrong with the event editor's form, by where it is said (docs/app-ios.md §4): under a field, under the
/// times, or in a line over the form when it belongs to no field. The same shape as the class editor's
/// `ItemFormErrors`, for a form without cells.
struct EventFormErrors: Equatable, Sendable {
    /// Lines over the form.
    var general: [FormIssue] = []
    var title: FormIssue?
    /// Under the start and the end — or the first and last day — in the order the server named them.
    var time: [FormIssue] = []
    var location: FormIssue?
    var memo: FormIssue?
    var color: FormIssue?

    init() {}

    var isEmpty: Bool {
        general.isEmpty && title == nil && time.isEmpty && location == nil && memo == nil && color == nil
    }

    /// Where a save that failed is said. A 400 goes under the fields its `details` name — the keys are the
    /// server's (`events.go`): `title`, `starts_at`, `ends_at`, `all_day`, `location`, `memo`, `color`. Whatever
    /// names no field is a line over the form, as is everything that is not a 400.
    init(_ failure: APIFailure) {
        guard case .validation(let details) = failure, !details.isEmpty else {
            general = [.failure(failure)]
            return
        }
        for key in details.keys.sorted() {
            switch key {
            case "title":
                // An empty title is caught before sending, so what the server refuses is its length.
                title = .titleTooLong
            case "starts_at":
                time.append(.startRejected)
            case "ends_at":
                time.append(.endNotAfterStart)
            case "all_day":
                time.append(.allDayRejected)
            case "location":
                location = .locationTooLong
            case "memo":
                memo = .memoTooLong
            case "color":
                color = .colorRejected
            default:
                if general.isEmpty {
                    general = [.failure(failure)]
                }
            }
        }
    }

    /// A part of the form something can be said at, from the top.
    enum Place: Hashable, Sendable {
        case general
        case title
        case time
        case location
        case memo
        case color
    }

    /// The first place, from the top of the form, where something is said: where the form scrolls to when a save
    /// fails. nil when nothing is wrong.
    var firstPlace: Place? {
        if !general.isEmpty { return .general }
        if title != nil { return .title }
        if !time.isEmpty { return .time }
        if location != nil { return .location }
        if memo != nil { return .memo }
        if color != nil { return .color }
        return nil
    }

    /// What still stands once the form has gone from `old` to `new`: an edit takes away what was said about the
    /// field it touched — any change of the times or of the all-day switch clears the times — and every line over
    /// the form.
    func remaining(after old: EventDraft, changedTo new: EventDraft) -> EventFormErrors {
        guard old != new else { return self }
        var errors = self
        errors.general = []
        if old.title != new.title { errors.title = nil }
        if old.isAllDay != new.isAllDay || old.start != new.start || old.end != new.end
            || old.firstDay != new.firstDay || old.lastDay != new.lastDay
        {
            errors.time = []
        }
        if old.location != new.location { errors.location = nil }
        if old.memo != new.memo { errors.memo = nil }
        if old.color != new.color { errors.color = nil }
        return errors
    }
}
