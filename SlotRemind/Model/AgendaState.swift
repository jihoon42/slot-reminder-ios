import Foundation

/// Where the agenda stands against the server, for the status line (design.md §6). One value at a time.
enum SyncState: Equatable, Sendable {
    /// Nothing has been loaded or restored yet.
    case unknown
    /// The last load succeeded. `lastSyncAt` is the agenda's `last_sync_at`; nil for demo accounts.
    case synced(lastSyncAt: Date?)
    /// The last load failed; the cached agenda is what is shown.
    case offline(lastSyncAt: Date?)
    /// The server paused the 42 sync (`paused_reason == token_invalid`, or `requestSync` answered 409); the user
    /// has to log in to 42 again. The agenda still loads from the mirror.
    case paused(lastSyncAt: Date?)

    var lastSyncAt: Date? {
        switch self {
        case .unknown: nil
        case .synced(let date), .offline(let date), .paused(let date): date
        }
    }
}

/// The device is in one zone and the server schedules in another, at another offset from UTC right now
/// (docs/app-ios.md §2): the Week tab's banner offers to change the server's zone with `updateMe`.
struct TimeZoneMismatch: Equatable, Sendable {
    let device: TimeZone
    let server: TimeZone
}

/// What the last refresh did about the 42 sync, for the status line and the Debug readout.
enum RefreshOutcome: Equatable, Sendable {
    /// `requestSync` answered: true when the server moved the sync forward, false when one ran within the last 60 s.
    case requested(Bool)
    /// No sync was asked for: demo accounts have none, a request less than 60 s old is not repeated
    /// (`getSyncStatus` is read instead), and after signing in to 42 again the server schedules one itself.
    case notRequested
    /// `requestSync` itself failed; the agenda was loaded regardless. `.syncPaused` when the server answered 409.
    case failed(APIFailure)
}
