import Foundation

/// The session state machine of docs/app-ios.md §5.1, as the screens see it.
enum SessionState: Equatable, Sendable {
    /// No session. The reason, when there is one, is shown on the login screen.
    case signedOut(SignedOutReason?)
    /// The in-app browser is up, a code is being exchanged, or a restored session is fetching its profile.
    case authenticating
    case signedIn(User)

    var user: User? {
        if case .signedIn(let user) = self {
            return user
        }
        return nil
    }
}

/// Why the app is at the login screen.
enum SignedOutReason: Equatable, Sendable {
    /// A 401 on an authenticated call, or `expires_at` in the past.
    case expired
    case loginFailed(LoginError)

    var message: String {
        switch self {
        case .expired:
            String(
                localized: "Your session has expired. Please log in again.",
                comment: "Shown after a 401 or an expired session"
            )
        case .loginFailed(let error):
            error.message
        }
    }
}

/// What signing in to 42 again, while signed in, came to (docs/app-ios.md §5.1).
enum ReloginOutcome: Equatable, Sendable {
    /// The same account answered: only the session token was replaced.
    case renewed(User)
    /// Another 42 account answered: the app is that user's from here on, as after a logout and a login.
    case switchedAccount(User)
    /// The user closed the browser. Nothing changed.
    case cancelled
    /// Nothing changed: the session from before is still the one in use.
    case failed(LoginError)
}
