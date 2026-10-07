import APIClient
import AuthenticationServices
import Foundation
import Observation

/// The session state machine of docs/app-ios.md §5.1. Screens read `state`; every transition happens here.
///
/// The token itself lives in `SessionVault` (Keychain); this class only knows whether there is one.
/// A 401 on any authenticated call reaches `sessionExpired()` through the vault's `expirations` stream,
/// so no screen looks at 401 responses.
@MainActor
@Observable
final class SessionStore {
    private(set) var state: SessionState

    /// Stable per-install id for `registerDevice` (step 6).
    var installID: String { vault.installID }

    @ObservationIgnored private let vault: SessionVault
    @ObservationIgnored private let client: Client
    @ObservationIgnored private let profiles: UserProfileCache
    @ObservationIgnored private let loginURL: URL
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var expiryWatcher: Task<Void, Never>?

    /// - Parameters:
    ///   - loginURL: `LoginLink.start(baseURL:)` — the page the in-app browser opens.
    ///   - now: the clock, replaceable in tests.
    init(
        vault: SessionVault,
        client: Client,
        profiles: UserProfileCache,
        loginURL: URL,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.vault = vault
        self.client = client
        self.profiles = profiles
        self.loginURL = loginURL
        self.now = now
        switch vault.restored {
        case .none:
            state = .signedOut(nil)
            profiles.save(nil)
        case .expired:
            state = .signedOut(.expired)
            profiles.save(nil)
        case .active:
            // A cached profile shows the app at once; `refresh()` then confirms it with `getMe`.
            state = profiles.load().map(SessionState.signedIn) ?? .authenticating
        }
        expiryWatcher = Task { [weak self] in
            for await _ in vault.expirations {
                self?.sessionExpired()
            }
        }
    }

    // MARK: - Login

    /// The 42 round trip: open `/auth/login?platform=ios` in the in-app browser, get `slotreminder://auth?code=…`
    /// back, exchange the code. `browser` is `WebAuthenticationSession.authenticate` in the app and a stub in tests.
    func logInWith42(browser: (URL) async throws -> URL) async {
        guard case .signedOut = state else { return }
        state = .authenticating
        let callback: URL
        do {
            callback = try await browser(loginURL)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            state = .signedOut(nil)
            return
        } catch {
            state = .signedOut(.loginFailed(.browserFailed))
            return
        }
        await completeLogin(callback: callback)
    }

    /// `slotreminder://auth?code=…`, from the browser session or from `onOpenURL` (docs/app-ios.md §4).
    func completeLogin(callback url: URL) async {
        if case .signedIn = state { return }
        switch LoginLink.parse(url) {
        case .success(let code):
            await logIn(code: code)
        case .failure(let error):
            state = .signedOut(.loginFailed(error))
        }
    }

    /// `POST /auth/exchange` with the one-time code.
    func logIn(code: String) async {
        state = .authenticating
        await attempt {
            try await exchange(code: code)
        }
    }

    private func exchange(code: String) async throws -> Components.Schemas.Session {
        switch try await client.exchangeLoginCode(.init(body: .json(.init(code: code)))) {
        case .ok(let ok):
            return try ok.body.json
        case .unauthorized, .badRequest:
            throw LoginError.loginCodeRejected
        case .undocumented(let status, _):
            throw LoginError.api(.unexpectedResponse(status: status))
        }
    }

    /// `POST /auth/demo` with the reviewer code (docs/app-ios.md §4).
    func logInDemo(code: String) async {
        state = .authenticating
        await attempt {
            switch try await client.demoLogin(.init(body: .json(.init(code: code)))) {
            case .ok(let ok):
                return try ok.body.json
            case .unauthorized:
                throw LoginError.demoCodeRejected
            case .notFound:
                throw LoginError.api(.demoDisabled)
            case .undocumented(let status, _):
                throw LoginError.api(.unexpectedResponse(status: status))
            }
        }
    }

    /// Runs one login call and applies its outcome: the session is adopted, or the reason is on the login screen.
    private func attempt(_ call: () async throws -> Components.Schemas.Session) async {
        do {
            _ = try await adopt(try await call())
        } catch let error as LoginError {
            state = .signedOut(.loginFailed(error))
        } catch {
            state = .signedOut(.loginFailed(.api(APIFailure(thrown: error))))
        }
    }

    /// A session the server issued: token to the Keychain, profile to the cache, state to `signedIn`.
    private func adopt(_ session: Components.Schemas.Session) async throws -> User {
        let user = User(session.user)
        do {
            try await vault.store(.init(token: session.session_token, expiresAt: session.expires_at))
        } catch {
            throw LoginError.keychainFailed
        }
        profiles.save(user)
        state = .signedIn(user)
        return user
    }

    // MARK: - Signing in again, changing the zone

    /// The 42 round trip once more while signed in (docs/app-ios.md §5.1): "Sign in" on the paused-sync banner.
    /// The app stays as it is while the browser is up. When the same account comes back only the session token is
    /// replaced; when another one does, the app is that user's from here on — `RootView` sees the user change and
    /// starts over, as after a logout and a login. A closed browser or a failure changes nothing: the session from
    /// before is still in use.
    ///
    /// The session that was replaced is left to run out on the server (§12): revoking it takes a `logout` sent
    /// with the old token, and a 401 on that call would sign the app out through the middleware.
    func logInAgainWith42(browser: (URL) async throws -> URL) async -> ReloginOutcome {
        guard case .signedIn(let previous) = state else { return .cancelled }
        let callback: URL
        do {
            callback = try await browser(loginURL)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return .cancelled
        } catch {
            return .failed(.browserFailed)
        }
        let code: String
        switch LoginLink.parse(callback) {
        case .success(let value): code = value
        case .failure(let error): return .failed(error)
        }
        do {
            let user = try await adopt(try await exchange(code: code))
            return user.id == previous.id ? .renewed(user) : .switchedAccount(user)
        } catch let error as LoginError {
            return .failed(error)
        } catch {
            return .failed(.api(APIFailure(thrown: error)))
        }
    }

    /// `PATCH /me` with a time zone (docs/app-ios.md §2): the server then expands the timetable and times the
    /// notifications in it. The profile becomes the server's answer; a failure changes nothing.
    func updateTimeZone(to identifier: String) async -> Result<User, APIFailure> {
        guard case .signedIn(let current) = state else { return .failure(.unauthorized) }
        do {
            switch try await client.updateMe(.init(body: .json(.init(timezone: identifier)))) {
            case .ok(let ok):
                let user = User(try ok.body.json)
                // Signed out, or another account in, while the call was under way: that answer is nobody's now.
                guard state.user?.id == current.id, user.id == current.id else { return .failure(.sessionExpired) }
                profiles.save(user)
                state = .signedIn(user)
                return .success(user)
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(.unexpectedResponse(status: status))
            }
        } catch {
            return .failure(APIFailure(thrown: error))
        }
    }

    /// `PATCH /me` with the device's language when the server has it and uses another (docs/app-ios.md §8): at
    /// login and on every return to the foreground. Best effort — a failure changes nothing and nobody is told; the
    /// next foreground tries again. The shared demo account keeps its language.
    func syncLocale(preferredLanguages: [String] = Locale.preferredLanguages) async {
        guard
            case .signedIn(let current) = state, !current.isDemo,
            let wanted = LocaleSync.wanted(for: current, preferredLanguages: preferredLanguages)
        else {
            return
        }
        let locale = Components.Schemas.Locale(rawValue: wanted.rawValue) ?? .en
        guard
            let response = try? await client.updateMe(.init(body: .json(.init(locale: locale)))),
            case .ok(let ok) = response, let schema = try? ok.body.json
        else {
            return
        }
        let user = User(schema)
        guard state.user?.id == current.id, user.id == current.id else { return }
        profiles.save(user)
        state = .signedIn(user)
    }

    /// `DELETE /me` (docs/app-ios.md §4): the account and everything it owns on the server — settings, timetables,
    /// events, feeds, devices; nothing on 42. Then, as after a logout, the session and the profile go and the app is
    /// at the login screen; `RootView` sees the user change and the other stores forget their data. A failure
    /// leaves everything as it is and is returned.
    func deleteAccount() async -> APIFailure? {
        guard case .signedIn = state else { return .unauthorized }
        do {
            switch try await client.deleteMe(.init()) {
            case .noContent:
                break
            case .unauthorized:
                return .unauthorized  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                return APIFailure.unexpected(status: status)
            }
        } catch {
            return APIFailure(thrown: error)
        }
        try? await vault.clear()
        profiles.save(nil)
        state = .signedOut(nil)
        return nil
    }

    // MARK: - Session upkeep

    /// Launch and every return to the foreground: drop an expired session, otherwise refresh the profile with `getMe`.
    func refresh() async {
        if case .signedOut = state { return }
        guard let expiresAt = await vault.expiresAt else {
            return  // a login is in progress; there is nothing to refresh yet
        }
        guard expiresAt > now() else {
            try? await vault.clear()
            sessionExpired()
            return
        }
        do {
            switch try await client.getMe(.init()) {
            case .ok(let ok):
                let user = User(try ok.body.json)
                profiles.save(user)
                state = .signedIn(user)
            case .unauthorized:
                try? await vault.clear()
                sessionExpired()
            case .undocumented(let status, _):
                await giveUpWithoutProfile(.unexpectedResponse(status: status))
            }
        } catch {
            let failure = APIFailure(thrown: error)
            if failure == .sessionExpired {
                sessionExpired()  // the vault has already forgotten the token
            } else {
                await giveUpWithoutProfile(failure)
            }
        }
    }

    /// `POST /auth/logout` (best effort), then forget the session locally whatever the server said.
    func logOut() async {
        _ = try? await client.logout(.init())
        try? await vault.clear()
        profiles.save(nil)
        state = .signedOut(nil)
    }

    /// A restored session without a cached profile (reinstall: Keychain kept, defaults gone) has nothing
    /// to show when `getMe` fails. Back to the login screen rather than an endless spinner.
    private func giveUpWithoutProfile(_ failure: APIFailure) async {
        guard case .authenticating = state else { return }
        try? await vault.clear()
        state = .signedOut(.loginFailed(.api(failure)))
    }

    /// The vault saw a 401 (through `AuthMiddleware`), or `refresh()` found `expires_at` in the past.
    private func sessionExpired() {
        if case .signedOut = state { return }  // a manual logout got there first; keep its reason
        profiles.save(nil)
        state = .signedOut(.expired)
    }
}
