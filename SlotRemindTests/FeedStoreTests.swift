import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The feed store (docs/app-ios.md §6) against a scripted server: the list, making a feed and the URL that comes
/// once, revoking, and how each way it can fail comes back — the 503 of a server without a public address first.
@MainActor
@Suite("FeedStore")
struct FeedStoreTests {
    @MainActor
    final class Harness {
        let store: FeedStore
        let transport: FakeTransport

        init(responses: [FakeTransport.Scripted]) throws {
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })]
            )
            store = FeedStore(client: client)
        }

        func paths() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path?.split(separator: "?").first ?? "")" }
        }

        func body(_ index: Int) async throws -> [String: Any] {
            let recorded = await transport.recorded
            let data = try #require(recorded[index].body)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
    }

    @Test("the list is read with the token, oldest first")
    func load() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "feeds")])
        await harness.store.load()
        #expect(harness.store.loadState == .loaded)
        #expect(harness.store.feeds.map(\.id) == [11, 12])
        #expect(harness.store.feed(id: 12)?.includesTimetable == true)
        #expect(await harness.paths() == ["GET /me/feeds"])
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")
    }

    @Test("a load that fails keeps the list and says so")
    func loadFailure() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "feeds"), .status(500)])
        await harness.store.load()
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.unexpectedResponse(status: 500)))
        #expect(harness.store.feeds.count == 2)
    }

    @Test("a new feed is POSTed with its four flags, joins the list, and answers with the URL")
    func create() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "feeds"), .json(status: 201, fixture: "feed-created"),
        ])
        await harness.store.load()
        let input = FeedInput(
            includeEvaluations: true, includeSlots: true, includeTimetable: false, includePersonal: false)
        let created = try await harness.store.create(input).get()
        #expect(created.feed.id == 13)
        #expect(created.url.absoluteString == "https://api.example.com/v1/feeds/fixture-feed-token.ics")
        #expect(harness.store.feeds.map(\.id) == [11, 12, 13])
        let body = try await harness.body(1)
        #expect(body["include_evaluations"] as? Bool == true && body["include_slots"] as? Bool == true)
        #expect(body["include_timetable"] as? Bool == false && body["include_personal"] as? Bool == false)
    }

    @Test("a 503 means this server has no feed URLs")
    func serviceUnavailable() async throws {
        let harness = try Harness(responses: [.status(503)])
        #expect(await harness.store.create(FeedInput()) == .failure(.serviceUnavailable))
        #expect(harness.store.feeds.isEmpty)
    }

    @Test("a 400 for too many feeds names the field")
    func tooMany() async throws {
        let harness = try Harness(responses: [.json(status: 400, fixture: "error-feeds-limit")])
        let result = await harness.store.create(FeedInput())
        #expect(result == .failure(.validation(["feeds": "at most 20 active feeds; revoke one first"])))
    }

    @Test("revoking removes the feed; one the server no longer had counts as revoked")
    func revoke() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "feeds"), .status(204), .json(status: 404, fixture: "error-not-found"),
        ])
        await harness.store.load()
        #expect(await harness.store.revoke(id: 11) == nil)
        #expect(harness.store.feeds.map(\.id) == [12])
        #expect(await harness.store.revoke(id: 12) == nil)
        #expect(harness.store.feeds.isEmpty)
        #expect(await harness.paths() == ["GET /me/feeds", "DELETE /me/feeds/11", "DELETE /me/feeds/12"])
    }

    nonisolated static let otherFailureCases: [(FakeTransport.Scripted, APIFailure)] = [
        (.networkFailure, .network),
        (.status(500), .unexpectedResponse(status: 500)),
    ]

    @Test("no network and a 5xx come back as such; a revoke that failed keeps the feed", arguments: otherFailureCases)
    func otherFailures(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "feeds"), response, response])
        await harness.store.load()
        #expect(await harness.store.create(FeedInput()) == .failure(expected))
        #expect(await harness.store.revoke(id: 11) == expected)
        #expect(harness.store.feeds.map(\.id) == [11, 12])
    }

    @Test("a logout forgets the list; a write that comes back after it changes nothing")
    func reset() async throws {
        let gate = GatedTransport(FakeTransport([.json(status: 201, fixture: "feed-created")]))
        let client = Client(
            serverURL: try #require(URL(string: "https://api.example.com/v1")),
            configuration: APIClientFactory.configuration, transport: gate,
            middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })])
        let store = FeedStore(client: client)
        let writing = Task { await store.create(FeedInput()) }
        try await Task.sleep(for: .milliseconds(50))
        store.sessionUserChanged(from: AgendaStoreTests.user, to: nil)
        await gate.open()
        #expect(await writing.value == .failure(.sessionExpired))
        #expect(store.feeds.isEmpty && store.loadState == .idle)
    }
}
