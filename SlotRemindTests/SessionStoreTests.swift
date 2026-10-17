import APIClient
import AuthenticationServices
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing
import os

@testable import SlotRemind

/// The state transitions of docs/app-ios.md §5.1 against a scripted server, an in-memory Keychain and a
/// throwaway UserDefaults suite. The real `AuthMiddleware` sits in the client, so 401 handling runs end to end.
@MainActor
@Suite("SessionStore")
struct SessionStoreTests {
    /// 2026-09-18T11:33:20Z, the tests' "now".
    static let fixedNow = Date(timeIntervalSince1970: 1_789_731_200)
    /// 2026-10-18T11:33:20Z, the `expires_at` of the fixtures.
    static let fixtureExpiry = Date(timeIntervalSince1970: 1_792_323_200)
    static let fixtureToken = "fixture-session-token"

    static let cachedUser = User(
        id: 123456,
        login: "student",
        displayName: "Student Name",
        imageURL: nil,
        campusID: 78,
        timeZoneIdentifier: "Asia/Seoul",
        locale: .ko,
        isDemo: false,
        createdAt: fixedNow
    )

    @MainActor
    final class Harness {
        let store: SessionStore
        let client: Client
        let transport: FakeTransport
        let vault: SessionVault
        let secrets: InMemorySecretStore
        let profiles: UserProfileCache
        /// The install's record on the server, which the store removes before a logout.
        let registrar: PushRegistrar
        /// Holds the requests `gating` names until the test opens it; nil when nothing is gated.
        let gate: GatedTransport?
        private let clock: OSAllocatedUnfairLock<Date>
        private let suite: String

        init(
            responses: [FakeTransport.Scripted],
            secrets: InMemorySecretStore = InMemorySecretStore(),
            cachedUser: User? = nil,
            gating: (@Sendable (HTTPRequest) -> Bool)? = nil
        ) throws {
            suite = "SessionStoreTests.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            profiles = UserProfileCache(defaults: defaults)
            profiles.save(cachedUser)
            self.secrets = secrets
            let clock = OSAllocatedUnfairLock(initialState: SessionStoreTests.fixedNow)
            self.clock = clock
            let fake = FakeTransport(responses)
            transport = fake
            let gate = gating.map { GatedTransport(fake, gating: $0) }
            self.gate = gate
            let clientTransport: any ClientTransport = gate.map { $0 as any ClientTransport } ?? fake
            let vault = SessionVault(secrets: secrets, now: SessionStoreTests.fixedNow)
            self.vault = vault
            let baseURL = try #require(URL(string: "https://api.example.com/v1"))
            client = Client(
                serverURL: baseURL,
                configuration: APIClientFactory.configuration,
                transport: clientTransport,
                middlewares: [
                    AuthMiddleware(token: { await vault.token }, onUnauthorized: { await vault.markExpired(token: $0) })
                ]
            )
            registrar = PushRegistrar(
                client: client, installID: vault.installID, describeDevice: { PushRegistrarTests.description },
                now: { clock.withLock { $0 } })
            store = SessionStore(
                vault: vault,
                client: client,
                profiles: profiles,
                loginURL: LoginLink.start(baseURL: baseURL),
                pushRegistrar: registrar,
                // A replaced session is revoked by a client of its own: its 401 ends nothing.
                sessionClient: { token in
                    Client(
                        serverURL: baseURL, configuration: APIClientFactory.configuration, transport: clientTransport,
                        middlewares: [AuthMiddleware(token: { token }, onUnauthorized: { _ in })])
                },
                now: { clock.withLock { $0 } }
            )
        }

        /// The requests so far, as "METHOD /path · Bearer <token>|none".
        func requests() async -> [String] {
            await transport.recorded.map {
                "\($0.method.rawValue) \($0.path ?? "") · \($0.authorization.map { $0.replacingOccurrences(of: "Bearer ", with: "") } ?? "none")"
            }
        }

        deinit {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }

        func advanceClock(by seconds: TimeInterval) {
            clock.withLock { $0 = $0.addingTimeInterval(seconds) }
        }
    }

    /// A secret store that already holds a session, as after a previous run of the app.
    static func seededSecrets(expiresAt: Date = fixtureExpiry) async throws -> InMemorySecretStore {
        let secrets = InMemorySecretStore()
        try await SessionVault(secrets: secrets, now: fixedNow).store(.init(token: fixtureToken, expiresAt: expiresAt))
        return secrets
    }

    // MARK: - Fresh install and login

    @Test("a fresh install starts signed out, with a stable install id")
    func freshInstall() throws {
        let harness = try Harness(responses: [])
        #expect(harness.store.state == .signedOut(nil))
        let installID = harness.store.installID
        #expect(UUID(uuidString: installID) != nil)
        #expect(harness.secrets.snapshot[SessionVault.installIDKey] == installID)
        #expect(SessionVault(secrets: harness.secrets).installID == installID)
    }

    @Test("logging in with 42 opens the login page, exchanges the callback code and signs in")
    func logInWith42() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "session")])
        var opened: URL?
        await harness.store.logInWith42 { url in
            opened = url
            return try #require(URL(string: "slotreminder://auth?code=one-time-code"))
        }

        #expect(opened?.absoluteString == "https://api.example.com/v1/auth/login?platform=ios")
        let user = try #require(harness.store.state.user)
        #expect(user.login == "student")
        #expect(user.displayName == "Student Name")
        #expect(user.campusID == 78)
        #expect(user.locale == .ko)
        #expect(user.isDemo == false)
        #expect(await harness.vault.token == Self.fixtureToken)
        let expiresAt = try #require(await harness.vault.expiresAt)
        #expect(abs(expiresAt.timeIntervalSince(Self.fixtureExpiry) - 0.123) < 0.001)
        #expect(harness.profiles.load() == user)

        let request = try #require(await harness.transport.recorded.first)
        #expect(request.method == .post)
        #expect(request.path == "/auth/exchange")
        #expect(request.authorization == nil)
        let body = try JSONDecoder().decode([String: String].self, from: try #require(request.body))
        #expect(body == ["code": "one-time-code"])
    }

    @Test("closing the browser goes back to the login screen without a message")
    func browserCancelled() async throws {
        let harness = try Harness(responses: [])
        await harness.store.logInWith42 { _ in throw ASWebAuthenticationSessionError(.canceledLogin) }
        #expect(harness.store.state == .signedOut(nil))
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test("any other browser failure is reported")
    func browserFailed() async throws {
        let harness = try Harness(responses: [])
        await harness.store.logInWith42 { _ in throw ASWebAuthenticationSessionError(.presentationContextInvalid) }
        #expect(harness.store.state == .signedOut(.loginFailed(.browserFailed)))
    }

    @Test(
        "callback errors from the server land on the login screen without a request",
        arguments: [
            ("slotreminder://auth?error=access_denied", LoginError.accessDenied),
            ("slotreminder://auth?error=intra_unavailable", .intraUnavailable),
            ("slotreminder://auth", .malformedCallback),
        ]
    )
    func callbackErrors(text: String, expected: LoginError) async throws {
        let harness = try Harness(responses: [])
        await harness.store.logInWith42 { _ in try #require(URL(string: text)) }
        #expect(harness.store.state == .signedOut(.loginFailed(expected)))
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test(
        "an auth link that arrives while no login is under way is somebody else's: it is ignored",
        arguments: ["slotreminder://auth?code=somebody-elses-code", "slotreminder://auth?error=access_denied"])
    func linkWithoutLogin(text: String) async throws {
        let harness = try Harness(responses: [])
        await harness.store.completeLogin(callback: try #require(URL(string: text)))
        #expect(harness.store.state == .signedOut(nil), "no login, no message")
        #expect(await harness.transport.recorded.isEmpty, "the code is not exchanged")
        #expect(await harness.vault.token == nil)
    }

    static let linkCode = URL(string: "slotreminder://auth?code=one-time-code")

    @Test("an auth link that arrives while the browser is up finishes the login; the browser's end changes nothing")
    func linkWhileBrowserIsUp() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "session")])
        let browser = Latch()
        let login = Task {
            await harness.store.logInWith42 { _ in
                await browser.wait()
                throw ASWebAuthenticationSessionError(.canceledLogin)
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.store.state == .authenticating)
        await harness.store.completeLogin(callback: try #require(Self.linkCode))
        let user = try #require(harness.store.state.user)
        #expect(user.login == "student")
        await browser.open()
        await login.value
        #expect(harness.store.state == .signedIn(user), "the browser closing afterwards is not a cancelled login")
        #expect(await harness.transport.recorded.count == 1, "one exchange")
    }

    @Test("when the link's exchange fails, the browser closing afterwards does not take the reason away")
    func linkWhileBrowserIsUpFails() async throws {
        let harness = try Harness(responses: [.status(503)])
        let browser = Latch()
        let login = Task {
            await harness.store.logInWith42 { _ in
                await browser.wait()
                throw ASWebAuthenticationSessionError(.canceledLogin)
            }
        }
        try await Task.sleep(for: .milliseconds(50))
        await harness.store.completeLogin(callback: try #require(Self.linkCode))
        #expect(harness.store.state == .signedOut(.loginFailed(.api(.serviceUnavailable))))
        await browser.open()
        await login.value
        #expect(harness.store.state == .signedOut(.loginFailed(.api(.serviceUnavailable))))
        #expect(await harness.transport.recorded.count == 1)
    }

    @Test(
        "a rejected or unreachable exchange leaves nothing behind",
        arguments: [
            (FakeTransport.Scripted.json(status: 401, fixture: "error-unauthorized"), LoginError.loginCodeRejected),
            (.json(status: 400, fixture: "error-validation"), .loginCodeRejected),
            (.networkFailure, .api(.network)),
            (.status(503), .api(.serviceUnavailable)),
        ]
    )
    func exchangeFails(response: FakeTransport.Scripted, expected: LoginError) async throws {
        let harness = try Harness(responses: [response])
        await harness.store.logIn(code: "one-time-code")
        #expect(harness.store.state == .signedOut(.loginFailed(expected)))
        #expect(await harness.vault.token == nil)
        #expect(harness.profiles.load() == nil)
    }

    @Test("the reviewer code opens the demo session")
    func demoLogin() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "session-demo")])
        await harness.store.logInDemo(code: "review-code")
        let user = try #require(harness.store.state.user)
        #expect(user.isDemo)
        #expect(user.login == "demo")
        #expect(user.campusID == nil)
        let request = try #require(await harness.transport.recorded.first)
        #expect(request.path == "/auth/demo")
        #expect(request.authorization == nil)
    }

    @Test(
        "demo login failures",
        arguments: [
            (FakeTransport.Scripted.json(status: 401, fixture: "error-unauthorized"), LoginError.demoCodeRejected),
            (.json(status: 404, fixture: "error-demo-disabled"), .api(.demoDisabled)),
        ]
    )
    func demoLoginFails(response: FakeTransport.Scripted, expected: LoginError) async throws {
        let harness = try Harness(responses: [response])
        await harness.store.logInDemo(code: "wrong")
        #expect(harness.store.state == .signedOut(.loginFailed(expected)))
        #expect(await harness.vault.token == nil)
    }

    // MARK: - Relaunch, refresh, expiry

    @Test("a relaunch shows the cached profile at once, then refreshes it with getMe")
    func relaunchRestores() async throws {
        let harness = try Harness(
            responses: [.json(status: 200, fixture: "me")],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(await harness.transport.recorded.isEmpty)

        await harness.store.refresh()
        let refreshed = try #require(harness.store.state.user)
        #expect(refreshed.displayName == "Student N.")
        #expect(refreshed.timeZoneIdentifier == "Europe/Paris")
        #expect(refreshed.locale == .fr)
        #expect(harness.profiles.load() == refreshed)
        let request = try #require(await harness.transport.recorded.first)
        #expect(request.method == .get)
        #expect(request.path == "/me")
        #expect(request.authorization == "Bearer \(Self.fixtureToken)")
    }

    // The spec's `User` lists `campus_id` among its optional properties, so a `/me` without the key decodes
    // (generated: `campus_id: Swift.Int?`). The server leaves it out for the demo account, whose seed campus is
    // no 42 campus (server 054ef9f, 2026-10-17); before that it sent the seed's `-1`.

    @Test("a /me without campus_id decodes, and the user it makes has no campus")
    func profileWithoutCampusDecodes() throws {
        let schema = try Fixtures.decode(Components.Schemas.User.self, from: "me-demo")
        #expect(schema.campus_id == nil)
        let user = User(schema)
        #expect(user.campusID == nil)
        #expect(user.id == -1 && user.login == "demo" && user.isDemo && user.displayName == nil)
    }

    @Test("a getMe answer without campus_id replaces the cached campus with none, and the settings row with it")
    func relaunchWithoutCampus() async throws {
        // The profile cached from a server that still sent the seed's campus.
        let cached = User(
            id: -1, login: "demo", displayName: nil, imageURL: nil, campusID: -1, timeZoneIdentifier: "Asia/Seoul",
            locale: .en, isDemo: true, createdAt: Self.fixedNow)
        let harness = try Harness(
            responses: [.json(status: 200, fixture: "me-demo")],
            secrets: try await Self.seededSecrets(),
            cachedUser: cached
        )
        #expect(harness.store.state.user?.campusID == -1)

        await harness.store.refresh()
        let refreshed = try #require(harness.store.state.user)
        #expect(refreshed.campusID == nil)
        #expect(refreshed.id == -1 && refreshed.login == "demo" && refreshed.isDemo)
        #expect(refreshed.timeZoneIdentifier == "Asia/Seoul" && refreshed.locale == .en)
        // The settings screen reads `session.state.user`: a nil campus means no "Campus" row (docs/app-ios.md §4).
        // The cache keeps the same profile, so the next launch does not bring the campus back.
        let saved = try #require(harness.profiles.load())
        #expect(saved == refreshed)
    }

    @Test("a relaunch without a cached profile fetches it before showing the app")
    func relaunchWithoutProfile() async throws {
        let harness = try Harness(
            responses: [.json(status: 200, fixture: "me")], secrets: try await Self.seededSecrets())
        #expect(harness.store.state == .authenticating)
        await harness.store.refresh()
        #expect(harness.store.state.user?.login == "student")
    }

    @Test(
        "a relaunch without a cached profile gives up when the server is unreachable or cannot answer",
        arguments: [(FakeTransport.Scripted.networkFailure, APIFailure.network), (.status(503), .serviceUnavailable)]
    )
    func relaunchWithoutProfileOffline(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try Harness(responses: [response], secrets: try await Self.seededSecrets())
        await harness.store.refresh()
        #expect(harness.store.state == .signedOut(.loginFailed(.api(expected))))
        #expect(await harness.vault.token == nil)
    }

    @Test("a network failure during refresh keeps the cached session")
    func refreshOffline() async throws {
        let harness = try Harness(
            responses: [.networkFailure],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        await harness.store.refresh()
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(await harness.vault.token == Self.fixtureToken)
    }

    @Test("an expired token is dropped at launch")
    func relaunchExpired() async throws {
        let secrets = try await Self.seededSecrets(expiresAt: Self.fixedNow.addingTimeInterval(-60))
        let harness = try Harness(responses: [], secrets: secrets, cachedUser: Self.cachedUser)
        #expect(harness.store.state == .signedOut(.expired))
        #expect(secrets.snapshot[SessionVault.sessionKey] == nil)
        #expect(harness.profiles.load() == nil)
    }

    @Test("a token that expires while the app is open is dropped on the next refresh, without a request")
    func expiresWhileOpen() async throws {
        let secrets = try await Self.seededSecrets(expiresAt: Self.fixedNow.addingTimeInterval(30))
        let harness = try Harness(responses: [], secrets: secrets, cachedUser: Self.cachedUser)
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        harness.advanceClock(by: 60)
        await harness.store.refresh()
        #expect(harness.store.state == .signedOut(.expired))
        #expect(await harness.vault.token == nil)
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test("a 401 on refresh signs out and forgets the token")
    func unauthorizedOnRefresh() async throws {
        let harness = try Harness(
            responses: [.json(status: 401, fixture: "error-unauthorized")],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        await harness.store.refresh()
        #expect(harness.store.state == .signedOut(.expired))
        #expect(await harness.vault.token == nil)
        #expect(harness.profiles.load() == nil)
    }

    @Test("a 401 on any authenticated call reaches the store through the middleware alone")
    func unauthorizedAnywhere() async throws {
        let harness = try Harness(
            responses: [.json(status: 401, fixture: "error-unauthorized")],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        // Not through the store: the kind of call the agenda screen makes from step 3 on.
        await #expect(throws: (any Error).self) {
            try await harness.client.getMe(.init())
        }
        #expect(await eventually { harness.store.state == .signedOut(.expired) })
        #expect(await harness.vault.token == nil)
    }

    @Test("a getMe that answers after a logout is nobody's: the app stays signed out")
    func lateRefreshAfterLogout() async throws {
        // GET /me waits at the gate; the logout's own two requests go straight through and answer first.
        let harness = try await Self.signedIn(
            responses: [.status(204), .status(204), .json(status: 200, fixture: "me")],
            gating: { $0.method == .get && $0.path == "/me" })
        let refreshing = Task { await harness.store.refresh() }
        try await Task.sleep(for: .milliseconds(50))
        await harness.store.logOut()
        #expect(harness.store.state == .signedOut(nil))
        await harness.gate?.open()
        await refreshing.value
        #expect(harness.store.state == .signedOut(nil), "the profile that came back late is nobody's")
        #expect(harness.profiles.load() == nil)
        #expect(await harness.vault.token == nil)
        #expect(
            await harness.requests().map { String($0.split(separator: " · ")[0]) } == [
                "DELETE /me/devices/\(harness.store.installID)", "POST /auth/logout", "GET /me",
            ])
    }

    @Test("a getMe that answers after another account signed in is the first user's: it is dropped")
    func lateRefreshAfterAccountSwitch() async throws {
        let harness = try await Self.signedIn(
            responses: [
                .json(status: 200, fixture: "session-other"), .status(204), .status(204),
                .json(status: 200, fixture: "me"),
            ],
            gating: { $0.method == .get && $0.path == "/me" })
        let refreshing = Task { await harness.store.refresh() }
        try await Task.sleep(for: .milliseconds(50))
        let outcome = await harness.store.logInAgainWith42 { _ in try #require(Self.callback) }
        let other = try #require(harness.store.state.user)
        #expect(outcome == .switchedAccount(other) && other.id == 654_321)
        await harness.gate?.open()
        await refreshing.value
        #expect(harness.store.state == .signedIn(other), "the first user's profile does not come back")
        #expect(harness.profiles.load() == other)
    }

    // MARK: - Signing in again

    static let renewedToken = "fixture-renewed-session-token"
    static let callback = URL(string: "slotreminder://auth?code=second-code")

    /// A store with a session in use, as the paused-sync banner finds it.
    static func signedIn(
        responses: [FakeTransport.Scripted], gating: (@Sendable (HTTPRequest) -> Bool)? = nil
    ) async throws -> Harness {
        try Harness(responses: responses, secrets: try await seededSecrets(), cachedUser: cachedUser, gating: gating)
    }

    @Test("signing in to 42 again with the same account replaces the token and revokes the session it replaced")
    func reloginSameAccount() async throws {
        let harness = try await Self.signedIn(responses: [
            .json(status: 200, fixture: "session-renewed"), .status(204),
        ])
        var opened: URL?
        let outcome = await harness.store.logInAgainWith42 { url in
            opened = url
            return try #require(Self.callback)
        }

        let user = try #require(harness.store.state.user)
        #expect(outcome == .renewed(user))
        #expect(user.id == Self.cachedUser.id)
        #expect(opened?.absoluteString == "https://api.example.com/v1/auth/login?platform=ios")
        #expect(await harness.vault.token == Self.renewedToken)
        #expect(harness.profiles.load() == user)

        let recorded = await harness.transport.recorded
        #expect(
            await harness.requests() == [
                "POST /auth/exchange · none", "POST /auth/logout · \(Self.fixtureToken)",
            ], "the code goes without the old token; the old session is revoked with it; the device stays the user's")
        let body = try JSONDecoder().decode([String: String].self, from: try #require(recorded.first?.body))
        #expect(body == ["code": "second-code"])
    }

    @Test(
        "another account answering the second login becomes the session's user, after the first's device and session go"
    )
    func reloginOtherAccount() async throws {
        let harness = try await Self.signedIn(responses: [
            .json(status: 200, fixture: "session-other"), .status(204), .status(204),
        ])
        let outcome = await harness.store.logInAgainWith42 { _ in try #require(Self.callback) }

        let user = try #require(harness.store.state.user)
        #expect(outcome == .switchedAccount(user))
        #expect(user.id == 654_321)
        #expect(user.login == "student2")
        #expect(await harness.vault.token == "fixture-other-session-token")
        #expect(harness.profiles.load() == user)
        #expect(
            await harness.requests() == [
                "POST /auth/exchange · none", "DELETE /me/devices/\(harness.store.installID) · \(Self.fixtureToken)",
                "POST /auth/logout · \(Self.fixtureToken)",
            ])
    }

    @Test(
        "a revocation that is refused or unreachable does not touch the new session",
        arguments: [FakeTransport.Scripted.json(status: 401, fixture: "error-unauthorized"), .networkFailure])
    func reloginRevocationFails(response: FakeTransport.Scripted) async throws {
        let harness = try await Self.signedIn(responses: [
            .json(status: 200, fixture: "session-other"), response, response,
        ])
        let outcome = await harness.store.logInAgainWith42 { _ in try #require(Self.callback) }
        let user = try #require(harness.store.state.user)
        #expect(outcome == .switchedAccount(user) && user.id == 654_321)
        #expect(await harness.vault.token == "fixture-other-session-token")
        try await Task.sleep(for: .milliseconds(50))
        #expect(harness.store.state == .signedIn(user), "a 401 on the old token is not an expired session")
    }

    @Test("a 401 on a request that carried the replaced token is ignored, one on the token in use is not")
    func expiredTokenMustBeTheCurrentOne() async throws {
        let harness = try await Self.signedIn(responses: [])
        await harness.vault.markExpired(token: "some-older-token")
        try await Task.sleep(for: .milliseconds(30))
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(await harness.vault.token == Self.fixtureToken)
        await harness.vault.markExpired(token: Self.fixtureToken)
        #expect(await eventually { harness.store.state == .signedOut(.expired) })
        #expect(await harness.vault.token == nil)
    }

    @Test("closing the browser while signing in again changes nothing")
    func reloginCancelled() async throws {
        let harness = try await Self.signedIn(responses: [])
        let outcome = await harness.store.logInAgainWith42 { _ in
            throw ASWebAuthenticationSessionError(.canceledLogin)
        }
        #expect(outcome == .cancelled)
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(await harness.vault.token == Self.fixtureToken)
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test("a browser that fails while signing in again is reported and changes nothing")
    func reloginBrowserFailed() async throws {
        let harness = try await Self.signedIn(responses: [])
        let outcome = await harness.store.logInAgainWith42 { _ in
            throw ASWebAuthenticationSessionError(.presentationContextInvalid)
        }
        #expect(outcome == .failed(.browserFailed))
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test(
        "a callback without a code while signing in again is reported and changes nothing",
        arguments: [
            ("slotreminder://auth?error=access_denied", LoginError.accessDenied),
            ("slotreminder://auth?error=intra_unavailable", .intraUnavailable),
            ("slotreminder://auth", .malformedCallback),
        ]
    )
    func reloginCallbackError(text: String, expected: LoginError) async throws {
        let harness = try await Self.signedIn(responses: [])
        let outcome = await harness.store.logInAgainWith42 { _ in try #require(URL(string: text)) }
        #expect(outcome == .failed(expected))
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test(
        "a rejected or unreachable exchange while signing in again keeps the session that was in use",
        arguments: [
            (FakeTransport.Scripted.json(status: 401, fixture: "error-unauthorized"), LoginError.loginCodeRejected),
            (.json(status: 400, fixture: "error-validation"), .loginCodeRejected),
            (.networkFailure, .api(.network)),
            (.status(503), .api(.serviceUnavailable)),
        ]
    )
    func reloginExchangeFails(response: FakeTransport.Scripted, expected: LoginError) async throws {
        let harness = try await Self.signedIn(responses: [response])
        let outcome = await harness.store.logInAgainWith42 { _ in try #require(Self.callback) }
        #expect(outcome == .failed(expected))
        // A 401 here is the code being refused, not the session ending: the app stays signed in.
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(await harness.vault.token == Self.fixtureToken)
        #expect(harness.profiles.load() == Self.cachedUser)
    }

    @Test("there is nothing to sign in to again when nobody is signed in")
    func reloginSignedOut() async throws {
        let harness = try Harness(responses: [])
        var opened = false
        let outcome = await harness.store.logInAgainWith42 { _ in
            opened = true
            return try #require(Self.callback)
        }
        #expect(outcome == .cancelled)
        #expect(!opened)
        #expect(harness.store.state == .signedOut(nil))
    }

    // MARK: - Time zone

    /// The `details` of the `error-timezone` fixture.
    nonisolated static let refusedZone = ["timezone": "unknown"]

    @Test("changing the time zone sends it to the server and adopts the profile it answers with")
    func updateTimeZone() async throws {
        let harness = try await Self.signedIn(responses: [.json(status: 200, fixture: "me")])
        let result = await harness.store.updateTimeZone(to: "Europe/Paris")

        let user = try #require(harness.store.state.user)
        #expect(result == .success(user))
        #expect(user.timeZoneIdentifier == "Europe/Paris")
        #expect(harness.profiles.load() == user)

        let request = try #require(await harness.transport.recorded.first)
        #expect(request.method == .patch)
        #expect(request.path == "/me")
        #expect(request.authorization == "Bearer \(Self.fixtureToken)")
        let body = try JSONDecoder().decode([String: String].self, from: try #require(request.body))
        #expect(body == ["timezone": "Europe/Paris"], "the locale is not sent along")
    }

    @Test(
        "a refused or unreachable time zone change leaves the profile as it was",
        arguments: [
            (FakeTransport.Scripted.json(status: 400, fixture: "error-timezone"), APIFailure.validation(refusedZone)),
            (.networkFailure, .network),
            (.status(500), .unexpectedResponse(status: 500)),
            (.status(503), .serviceUnavailable),
        ]
    )
    func updateTimeZoneFails(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try await Self.signedIn(responses: [response])
        let result = await harness.store.updateTimeZone(to: "Mars/Olympus_Mons")
        #expect(result == .failure(expected))
        #expect(harness.store.state == .signedIn(Self.cachedUser))
        #expect(harness.profiles.load() == Self.cachedUser)
        #expect(await harness.vault.token == Self.fixtureToken)
    }

    @Test("a time zone cannot be changed when nobody is signed in")
    func updateTimeZoneSignedOut() async throws {
        let harness = try Harness(responses: [])
        #expect(await harness.store.updateTimeZone(to: "Europe/Paris") == .failure(.unauthorized))
        #expect(await harness.transport.recorded.isEmpty)
    }

    // MARK: - Logout

    @Test("logging out removes the install's device, revokes the session and forgets it locally")
    func logOut() async throws {
        let harness = try Harness(
            responses: [.status(204), .status(204)],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        await harness.store.logOut()
        #expect(harness.store.state == .signedOut(nil))
        #expect(await harness.vault.token == nil)
        #expect(harness.profiles.load() == nil)
        #expect(
            await harness.requests() == [
                "DELETE /me/devices/\(harness.store.installID) · \(Self.fixtureToken)",
                "POST /auth/logout · \(Self.fixtureToken)",
            ])
    }

    @Test(
        "logging out still clears locally when the server refuses or is unreachable",
        arguments: [
            FakeTransport.Scripted.json(status: 401, fixture: "error-unauthorized"),
            .networkFailure,
        ]
    )
    func logOutDespiteFailure(response: FakeTransport.Scripted) async throws {
        let harness = try Harness(
            responses: [response, response],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        await harness.store.logOut()
        #expect(harness.store.state == .signedOut(nil))
        #expect(await harness.vault.token == nil)
        #expect(harness.profiles.load() == nil)
        #expect(await harness.transport.recorded.count == 2, "the device removal that failed does not stop the logout")
    }
}
