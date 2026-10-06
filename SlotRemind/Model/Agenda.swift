import APIClient
import Foundation

/// `getAgenda` for one range, converted (docs/app-ios.md §6). The store keeps one per week.
struct Agenda: Equatable, Sendable {
    /// Inclusive start of the range the items were fetched for.
    let from: Date
    /// Exclusive end.
    let to: Date
    let generatedAt: Date
    /// When the 42 data in this agenda was last refreshed; nil for demo accounts, which have no sync.
    let lastSyncAt: Date?
    /// Sorted by the server: start time, then kind (class, event, evaluation, slot window), then id.
    let items: [AgendaItem]
}

extension Agenda {
    init(_ schema: Components.Schemas.Agenda) {
        from = schema.from
        to = schema.to
        generatedAt = schema.generated_at
        lastSyncAt = schema.last_sync_at
        items = schema.items.map(AgendaItem.init)
    }
}

/// `getSyncStatus` / `requestSync`: where the 42 mirror sync stands for this user (architecture.md §5.2).
struct SyncStatus: Equatable, Sendable {
    enum PausedReason: Equatable, Sendable {
        /// The 42 refresh token was rejected; the sync stays paused until the user logs in again.
        case tokenInvalid
    }

    let lastSuccessAt: Date?
    let nextSyncAt: Date
    let consecutiveFailures: Int
    let pausedReason: PausedReason?
    /// True when a `requestSync` call moved the sync forward; false when one ran within the last 60 seconds,
    /// and always false from `getSyncStatus`.
    let requested: Bool
}

extension SyncStatus {
    init(_ schema: Components.Schemas.SyncStatus) {
        lastSuccessAt = schema.last_success_at
        nextSyncAt = schema.next_sync_at
        consecutiveFailures = schema.consecutive_failures
        pausedReason = schema.paused_reason.map { reason in
            switch reason {
            case .token_invalid: .tokenInvalid
            }
        }
        requested = schema.requested
    }
}
