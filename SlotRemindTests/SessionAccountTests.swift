import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The session store's two additions of step 5 (docs/app-ios.md §4, §8): deleting the account, and keeping the
/// server's language in step with the device's. The harness is `SessionStoreTests`'s.
@MainActor
@Suite("SessionStore · account and language")
struct SessionAccountTests {
    static func signedIn(responses: [FakeTransport.Scripted]) async throws -> SessionStoreTests.Harness {
        let harness = try SessionStoreTests.Harness(
            responses: responses, secrets: try await SessionStoreTests.seededSecrets(),
            cachedUser: SessionStoreTests.cachedUser)
        #expect(harness.store.state == .signedIn(SessionStoreTests.cachedUser))
        return harness
    }

    // MARK: - Deleting the account

    @Test(
        "the install's device goes, then DELETE /me, then the session and the profile; the app is at the login screen")
    func deleteAccount() async throws {
        let harness = try await Self.signedIn(responses: [.status(204), .status(204)])
        #expect(await harness.store.deleteAccount() == nil)
        #expect(harness.store.state == .signedOut(nil))
        #expect(await harness.vault.token == nil)
        #expect(harness.profiles.load() == nil)
        #expect(
            await harness.requests() == [
                "DELETE /me/devices/\(harness.store.installID) · \(SessionStoreTests.fixtureToken)",
                "DELETE /me · \(SessionStoreTests.fixtureToken)",
            ])
    }

    nonisolated static let deletionFailureCases: [(FakeTransport.Scripted, APIFailure)] = [
        (.networkFailure, .network),
        (.status(500), .unexpectedResponse(status: 500)),
        (.status(503), .serviceUnavailable),
    ]

    @Test(
        "a deletion that fails changes nothing, registers the device again and says why",
        arguments: deletionFailureCases)
    func deletionFails(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try await Self.signedIn(responses: [
            .status(204), response, .json(status: 200, fixture: "device"),
        ])
        #expect(await harness.store.deleteAccount() == expected)
        #expect(harness.store.state == .signedIn(SessionStoreTests.cachedUser))
        #expect(await harness.vault.token == SessionStoreTests.fixtureToken)
        #expect(
            await harness.requests().map { String($0.split(separator: " · ")[0]) } == [
                "DELETE /me/devices/\(harness.store.installID)", "DELETE /me",
                "PUT /me/devices/\(harness.store.installID)",
            ])
    }

    @Test("a 401 on the deletion signs out through the middleware, as everywhere")
    func deletionUnauthorized() async throws {
        let harness = try await Self.signedIn(responses: [
            .status(204), .json(status: 401, fixture: "error-unauthorized"),
        ])
        #expect(await harness.store.deleteAccount() == .sessionExpired)
        #expect(await eventually { harness.store.state == .signedOut(.expired) })
        #expect(await harness.transport.recorded.count == 2, "signed out: the device is not registered again")
    }

    @Test("signed out, there is nothing to delete")
    func deletionSignedOut() async throws {
        let harness = try SessionStoreTests.Harness(responses: [])
        #expect(await harness.store.deleteAccount() == .unauthorized)
    }

    // MARK: - The language

    @Test("a device language the server has, other than the user's, is sent with updateMe and becomes the profile")
    func syncLocale() async throws {
        let harness = try await Self.signedIn(responses: [.json(status: 200, fixture: "me-locale-en")])
        await harness.store.syncLocale(preferredLanguages: ["en-US", "ko-KR"])
        #expect(harness.store.state.user?.locale == .en)
        #expect(harness.profiles.load()?.locale == .en)
        let recorded = await harness.transport.recorded
        #expect(recorded.map { "\($0.method.rawValue) \($0.path ?? "")" } == ["PATCH /me"])
        let body = try JSONSerialization.jsonObject(with: try #require(recorded.first?.body)) as? [String: Any]
        #expect(body?["locale"] as? String == "en")
        #expect(body?["timezone"] == nil, "the zone is not touched")
    }

    nonisolated static let noCallCases: [[String]] = [
        ["ko-KR"],  // already the user's
        ["de-DE"],  // the server has no German
        [],
    ]

    @Test(
        "nothing is sent when the language is the user's already, or one the server does not have",
        arguments: noCallCases)
    func syncLocaleNoCall(languages: [String]) async throws {
        let harness = try await Self.signedIn(responses: [])
        await harness.store.syncLocale(preferredLanguages: languages)
        #expect(harness.store.state.user?.locale == .ko)
        #expect(await harness.transport.recorded.isEmpty)
    }

    @Test("a failure leaves the profile as it is; the demo account keeps its language")
    func syncLocaleFailureAndDemo() async throws {
        let harness = try await Self.signedIn(responses: [.networkFailure])
        await harness.store.syncLocale(preferredLanguages: ["fr-FR"])
        #expect(harness.store.state.user?.locale == .ko)

        let demo = try SessionStoreTests.Harness(
            responses: [], secrets: try await SessionStoreTests.seededSecrets(), cachedUser: AgendaStoreTests.demo)
        await demo.store.syncLocale(preferredLanguages: ["fr-FR"])
        #expect(await demo.transport.recorded.isEmpty)
    }
}
