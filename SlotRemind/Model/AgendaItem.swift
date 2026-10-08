import APIClient
import Foundation

/// One entry of the merged agenda (docs/app-ios.md §6): the generated `Components.Schemas.AgendaItem` converted
/// once, so screens never see the spec's shapes. The server decides conflicts; the app only reads `conflicts`.
enum AgendaItem: Equatable, Hashable, Sendable, Identifiable {
    case classOccurrence(ClassOccurrence)
    case event(PersonalEvent)
    case evaluation(Evaluation)
    case slotWindow(SlotWindow)

    enum Kind: Equatable, Hashable, Sendable, CaseIterable {
        case classOccurrence
        case event
        case evaluation
        case slotWindow
    }

    var kind: Kind {
        switch self {
        case .classOccurrence: .classOccurrence
        case .event: .event
        case .evaluation: .evaluation
        case .slotWindow: .slotWindow
        }
    }

    /// Stable across loads: evaluations and events by server id, classes by cell and occurrence, slot windows by
    /// start (the server identifies a window by its begin time too, data-model.md §6).
    var id: String {
        switch self {
        case .classOccurrence(let occurrence):
            "class:\(occurrence.itemID):\(Int(occurrence.startsAt.timeIntervalSince1970))"
        case .event(let event):
            "event:\(event.id)"
        case .evaluation(let evaluation):
            "evaluation:\(evaluation.id)"
        case .slotWindow(let window):
            "slot_window:\(Int(window.beginAt.timeIntervalSince1970))"
        }
    }

    var startsAt: Date {
        switch self {
        case .classOccurrence(let occurrence): occurrence.startsAt
        case .event(let event): event.startsAt
        case .evaluation(let evaluation): evaluation.beginAt
        case .slotWindow(let window): window.beginAt
        }
    }

    var endsAt: Date {
        switch self {
        case .classOccurrence(let occurrence): occurrence.endsAt
        case .event(let event): event.endsAt
        case .evaluation(let evaluation): evaluation.endAt
        case .slotWindow(let window): window.endAt
        }
    }

    /// Only personal events can be all-day; the server keeps their bounds at local midnights.
    var isAllDay: Bool {
        if case .event(let event) = self {
            return event.isAllDay
        }
        return false
    }

    /// Evaluations and slot windows come from 42; they are drawn over classes and events (design.md §5.3).
    var isIntraItem: Bool {
        switch self {
        case .evaluation, .slotWindow: true
        case .classOccurrence, .event: false
        }
    }

    /// Classes and events overlapping this item, as the server computed them. Empty for classes and events.
    var conflicts: [ConflictRef] {
        switch self {
        case .evaluation(let evaluation): evaluation.conflicts
        case .slotWindow(let window): window.conflicts
        case .classOccurrence, .event: []
        }
    }

    var hasConflict: Bool { !conflicts.isEmpty }

    /// `#RRGGBB` the user chose for a class or event; nil for 42 items and for uncoloured classes and events.
    var color: String? {
        switch self {
        case .classOccurrence(let occurrence): occurrence.color
        case .event(let event): event.color
        case .evaluation, .slotWindow: nil
        }
    }
}

/// One concrete occurrence of a weekly timetable cell, already expanded by the server in the user's zone.
struct ClassOccurrence: Equatable, Hashable, Sendable {
    let itemID: Int64
    let timetableID: Int64
    let title: String
    let color: String?
    let location: String?
    let startsAt: Date
    let endsAt: Date
}

struct PersonalEvent: Equatable, Hashable, Sendable {
    let id: Int64
    let title: String
    let startsAt: Date
    let endsAt: Date
    let isAllDay: Bool
    let location: String?
    let memo: String?
    let color: String?
}

struct Evaluation: Equatable, Hashable, Sendable {
    enum Role: Equatable, Hashable, Sendable {
        /// The user evaluates someone else.
        case corrector
        /// The user is being evaluated.
        case corrected
    }

    /// Derived by the server from `filled_at` / `cancelled_at`.
    enum Status: Equatable, Hashable, Sendable {
        case scheduled
        case completed
        case cancelled
    }

    struct Project: Equatable, Hashable, Sendable {
        let id: Int64
        let name: String
        let slug: String
    }

    struct Team: Equatable, Hashable, Sendable {
        let id: Int64
        let name: String?
    }

    /// 42 scale_team id.
    let id: Int64
    let role: Role
    let status: Status
    let beginAt: Date
    let endAt: Date
    let durationSeconds: Int
    /// nil until the server has looked the project up.
    let project: Project?
    let team: Team
    /// nil when 42 hides the corrector ("invisible").
    let correctorLogin: String?
    let correctedLogins: [String]
    let finalMark: Int?
    let flagName: String?
    let filledAt: Date?
    let cancelledAt: Date?
    let conflicts: [ConflictRef]
}

/// A contiguous run of free 15-minute chunks the user opened on the intra: an open, unbooked time.
struct SlotWindow: Equatable, Hashable, Sendable {
    /// 42 opens slots in chunks of 15 minutes.
    static let chunkSeconds = 15 * 60

    let beginAt: Date
    let endAt: Date
    let chunkCount: Int
    let conflicts: [ConflictRef]

    /// What can still be booked at `now` (docs/app-ios.md §4): a chunk that has begun cannot be, as on the
    /// intra, so the window starts at the quarter hour at or after `now` on the wall clock of `timeZone` (the
    /// cut), loses the chunks before it and the conflicts that end by it, and is nil once it ends by the cut. A
    /// window in the future is returned as it is. The result changes only when the cut does, every quarter hour.
    func remaining(after now: Date, in timeZone: TimeZone) -> SlotWindow? {
        let cut = TimeRules.quarterHourCeiling(now, in: timeZone)
        guard endAt > cut else { return nil }
        guard beginAt < cut else { return self }
        let consumed = Int(cut.timeIntervalSince(beginAt) / TimeInterval(Self.chunkSeconds))
        return SlotWindow(
            beginAt: cut, endAt: endAt, chunkCount: max(chunkCount - consumed, 1),
            conflicts: conflicts.filter { $0.endsAt > cut })
    }
}

extension AgendaItem {
    /// `items` as they can still be acted on at `now`: every slot window cut to its remaining part
    /// (`SlotWindow.remaining`), and gone once nothing remains; evaluations, weekly events and personal events are
    /// kept whole, past or not — they are history, not something to book.
    static func remaining(_ items: [AgendaItem], after now: Date, in timeZone: TimeZone) -> [AgendaItem] {
        items.compactMap { item in
            guard case .slotWindow(let window) = item else { return item }
            return window.remaining(after: now, in: timeZone).map(AgendaItem.slotWindow)
        }
    }
}

/// A class or personal event the server found overlapping an evaluation or slot window.
struct ConflictRef: Equatable, Hashable, Sendable {
    enum Kind: Equatable, Hashable, Sendable {
        case classOccurrence
        case event
    }

    let kind: Kind
    /// `item_id` for classes, the event id for events; the spec leaves it optional.
    let id: Int64?
    let title: String
    let startsAt: Date
    let endsAt: Date
}

// MARK: - From the generated schemas

extension AgendaItem {
    init(_ schema: Components.Schemas.AgendaItem) {
        switch schema {
        case ._class(let occurrence): self = .classOccurrence(ClassOccurrence(occurrence))
        case .event(let event): self = .event(PersonalEvent(event))
        case .evaluation(let evaluation): self = .evaluation(Evaluation(evaluation))
        case .slot_window(let window): self = .slotWindow(SlotWindow(window))
        }
    }
}

extension ClassOccurrence {
    init(_ schema: Components.Schemas.ClassOccurrence) {
        itemID = schema.item_id
        timetableID = schema.timetable_id
        title = schema.title
        color = schema.color
        location = schema.location
        startsAt = schema.starts_at
        endsAt = schema.ends_at
    }
}

extension PersonalEvent {
    init(_ schema: Components.Schemas.PersonalEvent) {
        id = schema.id
        title = schema.title
        startsAt = schema.starts_at
        endsAt = schema.ends_at
        isAllDay = schema.all_day
        location = schema.location
        memo = schema.memo
        color = schema.color
    }
}

extension Evaluation {
    init(_ schema: Components.Schemas.Evaluation) {
        id = schema.id
        role = Role(schema.role)
        status = Status(schema.status)
        beginAt = schema.begin_at
        endAt = schema.end_at
        durationSeconds = schema.duration_seconds
        project = schema.project.map { Project(id: $0.value1.id, name: $0.value1.name, slug: $0.value1.slug) }
        team = Team(id: schema.team.id, name: schema.team.name)
        correctorLogin = schema.corrector_login
        correctedLogins = schema.corrected_logins
        finalMark = schema.final_mark
        flagName = schema.flag_name
        filledAt = schema.filled_at
        cancelledAt = schema.cancelled_at
        conflicts = schema.conflicts.map(ConflictRef.init)
    }
}

extension Evaluation.Role {
    init(_ schema: Components.Schemas.Evaluation.rolePayload) {
        switch schema {
        case .corrector: self = .corrector
        case .corrected: self = .corrected
        }
    }
}

extension Evaluation.Status {
    init(_ schema: Components.Schemas.Evaluation.statusPayload) {
        switch schema {
        case .scheduled: self = .scheduled
        case .completed: self = .completed
        case .cancelled: self = .cancelled
        }
    }
}

extension SlotWindow {
    init(_ schema: Components.Schemas.SlotWindow) {
        beginAt = schema.begin_at
        endAt = schema.end_at
        chunkCount = schema.chunk_count
        conflicts = schema.conflicts.map(ConflictRef.init)
    }
}

extension ConflictRef {
    init(_ schema: Components.Schemas.ConflictRef) {
        switch schema._type {
        case ._class: kind = .classOccurrence
        case .event: kind = .event
        }
        id = schema.id
        title = schema.title
        startsAt = schema.starts_at
        endsAt = schema.ends_at
    }
}
