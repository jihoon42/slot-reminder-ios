import APIClient
import Foundation
import OpenAPIRuntime

/// What a failed API call means to the user (docs/app-ios.md §5.5).
///
/// Built from the server's `Error.code`, from a transport error, or from a status the spec does not
/// document — never from the raw server message, so no token or code can reach a screen.
enum APIFailure: Error, Hashable, Sendable {
    /// Field-level messages from `details`, keyed by field path.
    case validation([String: String])
    case unauthorized
    case forbidden
    case notFound
    /// `overlap`: a timetable cell would overlap another cell of the same timetable. The cell is the one the
    /// server could not place, as its `details` name it; nil when they do not.
    case overlap(CellTime?)
    case conflict
    case rateLimited
    case syncPaused
    case demoDisabled
    /// `internal`.
    case serverError
    /// 503: the server is up but cannot do this — a dependency is down, or a feature it is not configured for
    /// (feed URLs without `PUBLIC_BASE_URL`). Not in the spec's responses: it arrives as an undocumented status.
    case serviceUnavailable
    /// `AuthMiddleware` saw a 401 on an authenticated request; the session store has already signed out.
    case sessionExpired
    /// No response at all (`URLError`).
    case network
    /// An undocumented status, or a body the generated client could not decode.
    case unexpectedResponse(status: Int?)

    init(_ error: Components.Schemas._Error) {
        switch error.code {
        case .validation: self = .validation(Self.fieldMessages(error.details))
        case .unauthorized: self = .unauthorized
        case .forbidden: self = .forbidden
        case .not_found: self = .notFound
        case .overlap: self = .overlap(Self.overlapCell(error.details))
        case .conflict: self = .conflict
        case .rate_limited: self = .rateLimited
        case .sync_paused: self = .syncPaused
        case .demo_disabled: self = .demoDisabled
        case ._internal: self = .serverError
        }
    }

    /// Classifies whatever a generated call threw. The runtime wraps middleware and transport errors
    /// in `ClientError`, so the cause is unwrapped first.
    init(thrown error: any Error) {
        let cause = (error as? ClientError)?.underlyingError ?? error
        if cause is SessionExpiredError {
            self = .sessionExpired
        } else if cause is URLError {
            self = .network
        } else {
            self = Self.unexpected(status: (error as? ClientError)?.response?.status.code)
        }
    }

    /// A status the spec does not document for the call: 503 has a meaning of its own, the rest are what they are.
    static func unexpected(status: Int?) -> APIFailure {
        status == 503 ? .serviceUnavailable : .unexpectedResponse(status: status)
    }

    private static func fieldMessages(_ details: Components.Schemas._Error.detailsPayload?) -> [String: String] {
        details?.additionalProperties.value.compactMapValues { $0 as? String } ?? [:]
    }

    /// The cell of a 409: `{"weekday": 1, "start_minute": 540, "end_minute": 630}`, three numbers.
    private static func overlapCell(_ details: Components.Schemas._Error.detailsPayload?) -> CellTime? {
        guard
            let values = details?.additionalProperties.value,
            let weekday = JSONValues.integer(values["weekday"] ?? nil),
            let startMinute = JSONValues.integer(values["start_minute"] ?? nil),
            let endMinute = JSONValues.integer(values["end_minute"] ?? nil)
        else {
            return nil
        }
        return CellTime(weekday: weekday, startMinute: startMinute, endMinute: endMinute)
    }

    var message: String {
        switch self {
        case .validation:
            String(localized: "Some fields are not valid.", comment: "Error: the server rejected a field value")
        case .unauthorized, .sessionExpired:
            String(
                localized: "Your session has expired. Please log in again.",
                comment: "Shown after a 401 or an expired session"
            )
        case .forbidden:
            String(localized: "You do not have access to this.", comment: "Error: 403")
        case .notFound:
            String(
                localized: "This was already deleted.",
                comment: "Error: 404, what was being changed is no longer on the server")
        case .overlap:
            String(
                localized: "Overlaps another time in this timetable.",
                comment: "Error: 409 overlap, under a time of a class that overlaps another time of the same timetable"
            )
        case .conflict:
            String(localized: "This was changed elsewhere. Refresh and try again.", comment: "Error: 409 conflict")
        case .rateLimited:
            String(localized: "Too many attempts. Please wait a moment and try again.", comment: "Error: 429")
        case .syncPaused:
            String(
                localized: "Your 42 login has expired. Log in again to resume syncing.",
                comment: "Error: the server paused the 42 sync because its token is invalid"
            )
        case .demoDisabled:
            String(localized: "Reviewer login is not enabled on this server.", comment: "Error: demo mode is off")
        case .serverError, .unexpectedResponse:
            String(
                localized: "The server had a problem. Please try again in a moment.",
                comment: "Error: 5xx or an unexpected response"
            )
        case .serviceUnavailable:
            String(
                localized: "The server cannot do this right now. Please try again later.",
                comment: "Error: 503, the server is up but a dependency or feature is unavailable"
            )
        case .network:
            String(
                localized: "Could not reach the server. Check your connection and try again.",
                comment: "Error: no network"
            )
        }
    }
}
