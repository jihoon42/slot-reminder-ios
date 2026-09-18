import Foundation

/// Why a login attempt ended at the login screen (docs/app-ios.md §4, §5.5).
enum LoginError: Error, Equatable, Sendable {
    /// `?error=access_denied`: the user refused on the 42 consent page.
    case accessDenied
    /// `?error=intra_denied`: 42 rejected the authorization code.
    case intraDenied
    /// `?error=intra_unavailable`: 42 could not be reached.
    case intraUnavailable
    /// `?error=internal`: the server failed while finishing the login.
    case serverFailed
    /// The callback URL carried neither a code nor a known error.
    case malformedCallback
    /// The in-app browser failed for a reason other than the user closing it.
    case browserFailed
    /// `POST /auth/exchange` answered 401 or 400: the one-time code is unknown, expired or already used.
    case loginCodeRejected
    /// `POST /auth/demo` answered 401: the reviewer code is wrong.
    case demoCodeRejected
    /// The session could not be written to the Keychain.
    case keychainFailed
    case api(APIFailure)

    /// The `error` query value of the callback, as listed in the server's architecture doc §5.1.
    init?(callbackErrorCode: String) {
        switch callbackErrorCode {
        case "access_denied": self = .accessDenied
        case "intra_denied": self = .intraDenied
        case "intra_unavailable": self = .intraUnavailable
        case "internal": self = .serverFailed
        default: return nil
        }
    }

    var message: String {
        switch self {
        case .accessDenied:
            String(localized: "Login was cancelled on the 42 consent page.", comment: "Login error: access_denied")
        case .intraDenied:
            String(localized: "42 rejected the login. Please try again.", comment: "Login error: intra_denied")
        case .intraUnavailable:
            String(
                localized: "42 Intra is not reachable right now. Please try again later.",
                comment: "Login error: intra_unavailable"
            )
        case .serverFailed:
            String(
                localized: "The server had a problem during login. Please try again in a moment.",
                comment: "Login error: internal"
            )
        case .malformedCallback:
            String(localized: "The login link was incomplete. Please try again.", comment: "Login error: bad callback")
        case .browserFailed:
            String(localized: "The login browser could not be opened.", comment: "Login error: browser session failed")
        case .loginCodeRejected:
            String(
                localized: "The login code expired or was already used. Please log in again.",
                comment: "Login error: exchange 401"
            )
        case .demoCodeRejected:
            String(localized: "That access code was not accepted.", comment: "Login error: demo 401")
        case .keychainFailed:
            String(
                localized: "The session could not be saved on this device.",
                comment: "Login error: Keychain write failed")
        case .api(let failure):
            failure.message
        }
    }
}
