import APIClient
import AuthenticationServices
import Foundation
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
        private let clock: OSAllocatedUnfairLock<Date>
        private let suite: String

        init(
            responses: [FakeTransport.Scripted],
            secrets: InMemorySecretStore = InMemorySecretStore(),
            cachedUser: User? = nil
        ) throws {
            suite = "SessionStoreTests.\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            profiles = UserProfileCache(defaults: defaults)
            profiles.save(cachedUser)
            self.secrets = secrets
            let clock = OSAllocatedUnfairLock(initialState: SessionStoreTests.fixedNow)
            self.clock = clock
            transport = FakeTransport(responses)
            let vault = SessionVault(secrets: secrets, now: SessionStoreTests.fixedNow)
            self.vault = vault
            let baseURL = try #require(URL(string: "https://api.example.com/v1"))
            client = Client(
                serverURL: baseURL,
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [
                    AuthMiddleware(token: { await vault.token }, onUnauthorized: { await vault.markExpired() })
                ]
            )
            store = SessionStore(
                vault: vault,
                client: client,
                profiles: profiles,
                loginURL: LoginLink.start(baseURL: baseURL),
                now: { clock.withLock { $0 } }
            )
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
        await harness.store.completeLogin(callback: try #require(URL(string: text)))
        #expect(harness.store.state == .signedOut(.loginFailed(expected)))
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test(
        "a rejected or unreachable exchange leaves nothing behind",
        arguments: [
            (FakeTransport.Scripted.json(status: 401, fixture: "error-unauthorized"), LoginError.loginCodeRejected),
            (.json(status: 400, fixture: "error-validation"), .loginCodeRejected),
            (.networkFailure, .api(.network)),
            (.status(503), .api(.unexpectedResponse(status: 503))),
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

    @Test("a relaunch without a cached profile fetches it before showing the app")
    func relaunchWithoutProfile() async throws {
        let harness = try Harness(
            responses: [.json(status: 200, fixture: "me")], secrets: try await Self.seededSecrets())
        #expect(harness.store.state == .authenticating)
        await harness.store.refresh()
        #expect(harness.store.state.user?.login == "student")
    }

    @Test("a relaunch without a cached profile gives up when the server is unreachable")
    func relaunchWithoutProfileOffline() async throws {
        let harness = try Harness(responses: [.networkFailure], secrets: try await Self.seededSecrets())
        await harness.store.refresh()
        #expect(harness.store.state == .signedOut(.loginFailed(.api(.network))))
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

    // MARK: - Logout

    @Test("logging out revokes the session and forgets it locally")
    func logOut() async throws {
        let harness = try Harness(
            responses: [.status(204)],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        await harness.store.logOut()
        #expect(harness.store.state == .signedOut(nil))
        #expect(await harness.vault.token == nil)
        #expect(harness.profiles.load() == nil)
        let request = try #require(await harness.transport.recorded.first)
        #expect(request.method == .post)
        #expect(request.path == "/auth/logout")
        #expect(request.authorization == "Bearer \(Self.fixtureToken)")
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
            responses: [response],
            secrets: try await Self.seededSecrets(),
            cachedUser: Self.cachedUser
        )
        await harness.store.logOut()
        #expect(harness.store.state == .signedOut(nil))
        #expect(await harness.vault.token == nil)
        #expect(harness.profiles.load() == nil)
    }
}
