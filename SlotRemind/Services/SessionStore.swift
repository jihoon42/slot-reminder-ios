import APIClient
import AuthenticationServices
import Foundation
import Observation

/// The session state machine of docs/app-ios.md §5.1. Screens read `state`; every transition happens here.
///
/// The token itself lives in `SessionVault` (Keychain); this class only knows whether there is one.
/// A 401 on any authenticated call reaches `sessionExpired()` through the vault's `expirations` stream,
/// so no screen looks at 401 responses.
///
/// The server's record of this install (`PushRegistrar`, §5.3) is removed before a logout or the account's
/// deletion, and a session that is replaced by signing in to 42 again is revoked with its own token (§12-7).
@MainActor
@Observable
final class SessionStore {
    private(set) var state: SessionState

    /// Stable per-install id for `registerDevice`.
    var installID: String { vault.installID }

    @ObservationIgnored private let vault: SessionVault
    @ObservationIgnored private let client: Client
    @ObservationIgnored private let profiles: UserProfileCache
    @ObservationIgnored private let loginURL: URL
    @ObservationIgnored private let pushRegistrar: PushRegistrar?
    @ObservationIgnored private let sessionClient: @Sendable (String) -> Client
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private var expiryWatcher: Task<Void, Never>?
    /// Set while `logInWith42` has the in-app browser up: the only time a `slotreminder://auth` link that reaches
    /// `onOpenURL` can be this app's own round trip (docs/app-ios.md §5.1). Taken by whichever ends the round trip
    /// first — the browser's return, or the link.
    @ObservationIgnored private var isAwaitingCallback = false

    /// - Parameters:
    ///   - loginURL: `LoginLink.start(baseURL:)` — the page the in-app browser opens.
    ///   - pushRegistrar: the server's record of this install, removed before a logout; nil where there is none.
    ///   - sessionClient: a client that speaks with the given session token and whose 401 ends nothing — what a
    ///     session being replaced is revoked with.
    ///   - now: the clock, replaceable in tests.
    init(
        vault: SessionVault,
        client: Client,
        profiles: UserProfileCache,
        loginURL: URL,
        pushRegistrar: PushRegistrar? = nil,
        sessionClient: @escaping @Sendable (String) -> Client,
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.vault = vault
        self.client = client
        self.profiles = profiles
        self.loginURL = loginURL
        self.pushRegistrar = pushRegistrar
        self.sessionClient = sessionClient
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
    /// While the browser is up the same link may instead reach `completeLogin` through `onOpenURL` and end the
    /// round trip; whatever the browser comes back with after that — the link again, or a cancellation — is about a
    /// login that is already decided and changes nothing.
    func logInWith42(browser: (URL) async throws -> URL) async {
        guard case .signedOut = state else { return }
        state = .authenticating
        isAwaitingCallback = true
        let callback: URL
        do {
            callback = try await browser(loginURL)
        } catch {
            guard takeCallback() else { return }
            if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                state = .signedOut(nil)
            } else {
                state = .signedOut(.loginFailed(.browserFailed))
            }
            return
        }
        guard takeCallback() else { return }
        await finishLogin(callback: callback)
    }

    /// `slotreminder://auth?code=…` from `onOpenURL` (docs/app-ios.md §4, §5.1): taken only while `logInWith42`
    /// has the browser up — the one time such a link can be this app's own round trip. At any other time it is a
    /// code somebody else obtained and sent along, which would sign this device in to their account: ignored.
    func completeLogin(callback url: URL) async {
        guard takeCallback() else { return }
        await finishLogin(callback: url)
    }

    /// Whether the round trip is still waiting for its callback; after this it no longer is.
    private func takeCallback() -> Bool {
        defer { isAwaitingCallback = false }
        return isAwaitingCallback
    }

    private func finishLogin(callback url: URL) async {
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
            throw LoginError.api(APIFailure.unexpected(status: status))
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
                throw LoginError.api(APIFailure.unexpected(status: status))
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
    /// The session that is replaced is revoked with its own token once the new one is in hand (§12-7), through a
    /// client whose 401 ends nothing; when another account takes over, the install's device record — the first
    /// user's until the second registers — goes first. Both best effort.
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
            let session = try await exchange(code: code)
            let switched = session.user.id != previous.id
            await revokeCurrentSession(unregisteringDevice: switched)
            let user = try await adopt(session)
            return switched ? .switchedAccount(user) : .renewed(user)
        } catch let error as LoginError {
            return .failed(error)
        } catch {
            return .failed(.api(APIFailure(thrown: error)))
        }
    }

    /// `logout` with the token in use, sent by a client of its own so that a 401 on it means nothing to the
    /// session store; before it, when asked, `unregisterDevice` with the same token (docs/app-ios.md §5.1).
    private func revokeCurrentSession(unregisteringDevice: Bool) async {
        guard let token = await vault.token else { return }
        let client = sessionClient(token)
        if unregisteringDevice {
            _ = await PushRegistrar.unregister(installID: vault.installID, client: client)
        }
        _ = try? await client.logout(.init())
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
                return .failure(APIFailure.unexpected(status: status))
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
    /// events, feeds, devices; nothing on 42. This install's device record goes first (§5.3), so that no push is
    /// on its way while the account disappears. Then, as after a logout, the session and the profile go and the
    /// app is at the login screen; `RootView` sees the user change and the other stores forget their data. A
    /// failure leaves everything as it is — the device is registered again — and is returned.
    func deleteAccount() async -> APIFailure? {
        guard case .signedIn = state else { return .unauthorized }
        _ = await pushRegistrar?.unregister()
        let failure: APIFailure?
        do {
            switch try await client.deleteMe(.init()) {
            case .noContent:
                failure = nil
            case .unauthorized:
                failure = .unauthorized  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                failure = APIFailure.unexpected(status: status)
            }
        } catch {
            failure = APIFailure(thrown: error)
        }
        if let failure {
            if failure != .sessionExpired {
                await pushRegistrar?.sessionStarted()
            }
            return failure
        }
        try? await vault.clear()
        profiles.save(nil)
        state = .signedOut(nil)
        return nil
    }

    // MARK: - Session upkeep

    /// Launch and every return to the foreground: drop an expired session, otherwise refresh the profile with `getMe`.
    /// The answer is applied only while the session is still the one the call began with (`isStillCurrent`): a
    /// foreground refresh can cross a logout or another account signing in, and the profile that comes back late
    /// must not cover the new state.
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
        let started = state.user
        do {
            switch try await client.getMe(.init()) {
            case .ok(let ok):
                let user = User(try ok.body.json)
                guard isStillCurrent(started, answered: user) else { return }
                profiles.save(user)
                state = .signedIn(user)
            case .unauthorized:
                try? await vault.clear()
                sessionExpired()
            case .undocumented(let status, _):
                await giveUpWithoutProfile(APIFailure.unexpected(status: status))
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

    /// `unregisterDevice` and `POST /auth/logout` (both best effort), then forget the session locally whatever the
    /// server said.
    func logOut() async {
        _ = await pushRegistrar?.unregister()
        _ = try? await client.logout(.init())
        try? await vault.clear()
        profiles.save(nil)
        state = .signedOut(nil)
    }

    /// Whether the session is still the one a call began with for `started` — nil while a restored session was
    /// fetching its profile: nobody signed out since, the same user is in (or still none), and the server's answer
    /// is that user's. `updateTimeZone` and `syncLocale` keep the same rule inline.
    private func isStillCurrent(_ started: User?, answered: User) -> Bool {
        if case .signedOut = state { return false }
        return state.user?.id == started?.id && started.map { $0.id == answered.id } ?? true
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
