import APIClient
import Foundation

/// One row of the notification history (docs/app-ios.md §4): `Components.Schemas.Notification` converted once. The
/// server renders the title and the body in the user's locale when it plans the notification, so they are shown as
/// they are — also for a kind this app does not know, which is a plain row (`kind` nil, `unknownKind` the server's
/// word; `UnknownKindMiddleware` lets such a row through the generated decoder). (Not `Notification`: Foundation
/// has one.)
struct NotificationItem: Equatable, Hashable, Sendable, Identifiable {
    /// The spec's `kind` (data-model.md §6).
    enum Kind: Equatable, Hashable, Sendable, CaseIterable {
        case evaluationCreated
        case evaluationCancelled
        case evaluationRescheduled
        case evaluationReminder
        case slotReminder
        case conflict
        case dailyDigest
        /// The server could not refresh the 42 login and paused the sync.
        case intraTokenInvalid
        /// An exam the user is registered for begins in a lead's time (1.1).
        case examReminder
        /// The exam overlaps a class or a personal event (1.1).
        case examConflict
        /// The user has a slot open during their own exam (1.1).
        case examSlotOpen
    }

    enum Status: Equatable, Hashable, Sendable, CaseIterable {
        /// Not due yet.
        case pending
        case sent
        /// Every delivery attempt failed.
        case failed
        /// Withdrawn before it was due: the evaluation moved or was cancelled.
        case cancelled
    }

    let id: Int64
    /// nil for a kind this app does not know (a server newer than the app); `unknownKind` then has its name.
    let kind: Kind?
    /// The server's `kind` when the app does not know it; nil for a known kind.
    let unknownKind: String?
    let title: String
    let body: String
    let status: Status
    /// When it was, or is, due.
    let scheduledFor: Date
    let sentAt: Date?
    let createdAt: Date
    /// `data.evaluation_id`: the evaluation the notification is about, when it is about one.
    let evaluationID: Int64?
    /// `data.exam_id`: the exam the notification is about, when it is about one (1.1).
    let examID: Int64?
    /// `data.window_begin` and `data.window_end`: the open slot window a slot reminder is about, as it was when the
    /// reminder was planned. The agenda's window is found by overlap with this range (`Router.slotWindow`): its
    /// begin may have moved since — a chunk that has begun is not shown (docs/app-ios.md §4), or the intra changed it.
    let slotWindowBegin: Date?
    let slotWindowEnd: Date?

    init(
        id: Int64, kind: Kind?, unknownKind: String? = nil, title: String, body: String, status: Status,
        scheduledFor: Date, sentAt: Date?, createdAt: Date, evaluationID: Int64? = nil, examID: Int64? = nil,
        slotWindowBegin: Date? = nil, slotWindowEnd: Date? = nil
    ) {
        self.id = id
        self.kind = kind
        self.unknownKind = unknownKind
        self.title = title
        self.body = body
        self.status = status
        self.scheduledFor = scheduledFor
        self.sentAt = sentAt
        self.createdAt = createdAt
        self.evaluationID = evaluationID
        self.examID = examID
        self.slotWindowBegin = slotWindowBegin
        self.slotWindowEnd = slotWindowEnd
    }
}

/// One page of `listNotifications`, newest first.
struct NotificationPage: Equatable, Sendable {
    let items: [NotificationItem]
    /// The `offset` of the next page; nil when this was the last.
    let nextOffset: Int?
}

// MARK: - From the generated schemas

extension NotificationItem {
    init(_ schema: Components.Schemas.Notification) {
        let data = schema.data?.additionalProperties.value ?? [:]
        id = schema.id
        // The middleware's mark comes first: the `kind` it left is a stand-in (docs/app-ios.md §4).
        if let unknown = data[UnknownKindMiddleware.markKey] ?? nil, let name = unknown as? String {
            kind = nil
            unknownKind = name
        } else {
            kind = Kind(schema.kind)
            unknownKind = nil
        }
        title = schema.title
        body = schema.body
        status = Status(schema.status)
        scheduledFor = schema.scheduled_for
        sentAt = schema.sent_at
        createdAt = schema.created_at
        evaluationID = JSONValues.integer(data["evaluation_id"] ?? nil).map(Int64.init)
        examID = JSONValues.integer(data["exam_id"] ?? nil).map(Int64.init)
        slotWindowBegin = JSONValues.date(data["window_begin"] ?? nil)
        slotWindowEnd = JSONValues.date(data["window_end"] ?? nil)
    }
}

extension NotificationItem.Kind {
    init(_ schema: Components.Schemas.Notification.kindPayload) {
        switch schema {
        case .eval_created: self = .evaluationCreated
        case .eval_cancelled: self = .evaluationCancelled
        case .eval_rescheduled: self = .evaluationRescheduled
        case .eval_reminder: self = .evaluationReminder
        case .slot_reminder: self = .slotReminder
        case .conflict: self = .conflict
        case .daily_digest: self = .dailyDigest
        case .intra_token_invalid: self = .intraTokenInvalid
        case .exam_reminder: self = .examReminder
        case .exam_conflict: self = .examConflict
        case .exam_slot_open: self = .examSlotOpen
        }
    }
}

extension NotificationItem.Status {
    init(_ schema: Components.Schemas.Notification.statusPayload) {
        switch schema {
        case .pending: self = .pending
        case .sent: self = .sent
        case .failed: self = .failed
        case .cancelled: self = .cancelled
        }
    }
}

extension NotificationPage {
    init(_ schema: Components.Schemas.NotificationPage) {
        items = schema.items.map(NotificationItem.init)
        nextOffset = schema.next_offset
    }
}
