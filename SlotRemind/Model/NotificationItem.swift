import APIClient
import Foundation

/// One row of the notification history (docs/app-ios.md §4): `Components.Schemas.Notification` converted once. The
/// server renders the title and the body in the user's locale when it plans the notification, so they are shown as
/// they are. (Not `Notification`: Foundation has one.)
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
    let kind: Kind
    let title: String
    let body: String
    let status: Status
    /// When it was, or is, due.
    let scheduledFor: Date
    let sentAt: Date?
    let createdAt: Date
    /// `data.evaluation_id`: the evaluation the notification is about, when it is about one.
    let evaluationID: Int64?
    /// `data.window_begin` and `data.window_end`: the open slot window a slot reminder is about, as it was when the
    /// reminder was planned. The agenda's window is found by overlap with this range (`Router.slotWindow`): its
    /// begin may have moved since — a chunk that has begun is not shown (docs/app-ios.md §4), or the intra changed it.
    let slotWindowBegin: Date?
    let slotWindowEnd: Date?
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
        id = schema.id
        kind = Kind(schema.kind)
        title = schema.title
        body = schema.body
        status = Status(schema.status)
        scheduledFor = schema.scheduled_for
        sentAt = schema.sent_at
        createdAt = schema.created_at
        let data = schema.data?.additionalProperties.value ?? [:]
        evaluationID = JSONValues.integer(data["evaluation_id"] ?? nil).map(Int64.init)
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
