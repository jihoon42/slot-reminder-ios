import APIClient
import Foundation

/// One exam session the user is registered for, as `GET /me/exams` mirrors it from the intra (docs/app-ios.md §4
/// "Home", §6): its name, time and place, the classes and events it overlaps — the agenda's rule, computed by the
/// server — and the open slot windows the user has during it: a slot left open during one's own exam gets booked,
/// and that evaluation then has to be cancelled.
struct Exam: Equatable, Hashable, Sendable, Identifiable {
    /// 42 exam id.
    let id: Int64
    let name: String
    let beginAt: Date
    let endAt: Date
    /// The intra's location string, e.g. "cluster3"; nil when the intra gives none.
    let location: String?
    /// 42 campus id of the session.
    let campusID: Int?
    /// Classes and personal events overlapping the exam; all-day events never conflict.
    let conflicts: [ConflictRef]
    /// The user's open (unbooked) slot windows overlapping the exam, earliest first.
    let openSlotWindows: [ExamSlotWindow]

    var hasConflict: Bool { !conflicts.isEmpty }
    var hasOpenSlots: Bool { !openSlotWindows.isEmpty }

    /// The exam's symbol (design.md §4.4), wherever an exam is shown: the Home tab, its sheet, the history.
    static let symbolName = "pencil.and.list.clipboard"
    /// The badge of a slot left open during an exam (design.md §4.4).
    static let openSlotSymbolName = "clock.badge.exclamationmark"
}

/// A run of free 15-minute chunks the user has open during an exam.
struct ExamSlotWindow: Equatable, Hashable, Sendable {
    let beginAt: Date
    let endAt: Date
    let chunkCount: Int
}

/// `listExams` for one range.
struct ExamList: Equatable, Sendable {
    /// Whether the exam mirror is on for this account; `items` is empty when it is not, and the screen hides it.
    let isEnabled: Bool
    /// When the registrations were last read from the intra; nil until the first read.
    let asOf: Date?
    /// Registered exams overlapping the range, by start time.
    let items: [Exam]
}

// MARK: - From the generated schemas

extension Exam {
    init(_ schema: Components.Schemas.Exam) {
        id = schema.id
        name = schema.name
        beginAt = schema.begin_at
        endAt = schema.end_at
        location = schema.location.flatMap { $0.isEmpty ? nil : $0 }
        campusID = schema.campus_id
        conflicts = schema.conflicts.map(ConflictRef.init)
        openSlotWindows = schema.open_slot_windows.map(ExamSlotWindow.init)
    }
}

extension ExamSlotWindow {
    init(_ schema: Components.Schemas.ExamSlotWindow) {
        beginAt = schema.begin_at
        endAt = schema.end_at
        chunkCount = schema.chunk_count
    }
}

extension ExamList {
    init(_ schema: Components.Schemas.ExamList) {
        isEnabled = schema.enabled
        asOf = schema.as_of
        items = schema.items.map(Exam.init)
    }
}
