import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The history store (docs/app-ios.md §6) against a scripted server: the first page, the next pages by
/// `next_offset`, pulling to start over, and the failures.
@MainActor
@Suite("NotificationHistoryStore")
struct NotificationHistoryStoreTests {
    @MainActor
    final class Harness {
        let store: NotificationHistoryStore
        let transport: FakeTransport

        init(responses: [FakeTransport.Scripted]) throws {
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [
                    AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in }),
                    UnknownKindMiddleware(),
                ]
            )
            store = NotificationHistoryStore(client: client)
        }

        /// The recorded requests with their query, so the offsets can be checked.
        func requests() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path ?? "")" }
        }
    }

    @Test("a page with a kind this app does not know still loads: that row is plain, the exam rows carry their exam")
    func unknownKind() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "notifications-unknown-kind")])
        await harness.store.load()
        #expect(harness.store.loadState == .loaded)
        #expect(harness.store.items.map(\.id) == [905, 904, 903])
        #expect(harness.store.items.map(\.kind) == [.examSlotOpen, nil, .examReminder])
        let unknown = harness.store.items[1]
        #expect(unknown.unknownKind == "weekly_report" && unknown.title == "Your week" && unknown.status == .sent)
        #expect(PushRoute(unknown) == nil)
        #expect(harness.store.items.map(\.examID) == [7301, nil, 7301])
        #expect(PushRoute(harness.store.items[0]) == .exam(id: 7301))
        #expect(!harness.store.hasMore)
    }

    @Test("the first page is read with the default page size from offset 0, and the next by next_offset")
    func pages() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "notifications-page1"), .json(status: 200, fixture: "notifications-page2"),
        ])
        await harness.store.load()
        #expect(harness.store.loadState == .loaded)
        #expect(harness.store.items.map(\.id) == [903, 902, 901])
        #expect(harness.store.nextOffset == 3 && harness.store.hasMore)

        await harness.store.loadMore()
        #expect(
            harness.store.items.map(\.id) == [903, 902, 901, 900],
            "901 came twice — the pages shifted — and is kept once")
        #expect(harness.store.nextOffset == nil && !harness.store.hasMore)
        #expect(!harness.store.isLoadingMore && harness.store.loadMoreFailure == nil)
        #expect(
            await harness.requests() == [
                "GET /me/notifications?limit=30&offset=0", "GET /me/notifications?limit=30&offset=3",
            ])
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")

        await harness.store.loadMore()
        #expect(await harness.requests().count == 2, "nothing more to ask for")
    }

    @Test("pulling to refresh starts over from offset 0 and replaces the list")
    func refresh() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "notifications-page1"), .json(status: 200, fixture: "notifications-page2"),
            .json(status: 200, fixture: "notifications-page2"),
        ])
        await harness.store.load()
        await harness.store.loadMore()
        await harness.store.load()
        #expect(harness.store.items.map(\.id) == [901, 900])
        #expect(harness.store.nextOffset == nil)
        #expect(await harness.requests().last == "GET /me/notifications?limit=30&offset=0")
    }

    @Test("an empty history is loaded and complete")
    func empty() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "notifications-empty")])
        await harness.store.load()
        #expect(harness.store.loadState == .loaded && harness.store.items.isEmpty && !harness.store.hasMore)
    }

    @Test("a first page that fails says so and keeps what was there; a next page that fails is said at the end")
    func failures() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "notifications-page1"), .networkFailure, .status(500),
            .json(status: 200, fixture: "notifications-page2"),
        ])
        await harness.store.load()
        await harness.store.loadMore()
        #expect(harness.store.loadMoreFailure == .network)
        #expect(harness.store.items.count == 3 && harness.store.nextOffset == 3, "the page can be asked for again")
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.unexpectedResponse(status: 500)))
        #expect(harness.store.items.count == 3, "the list stays")
        #expect(harness.store.loadMoreFailure == nil, "a new first page clears it")
        await harness.store.load()
        #expect(harness.store.loadState == .loaded && harness.store.items.map(\.id) == [901, 900])
    }

    @Test("a logout forgets the history and drops a page still on its way")
    func reset() async throws {
        let gate = GatedTransport(FakeTransport([.json(status: 200, fixture: "notifications-page1")]))
        let client = Client(
            serverURL: try #require(URL(string: "https://api.example.com/v1")),
            configuration: APIClientFactory.configuration, transport: gate,
            middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })])
        let store = NotificationHistoryStore(client: client)
        let loading = Task { await store.load() }
        try await Task.sleep(for: .milliseconds(50))
        store.sessionUserChanged(from: AgendaStoreTests.user, to: nil)
        await gate.open()
        await loading.value
        #expect(store.items.isEmpty && store.loadState == .idle && store.nextOffset == nil)
    }
}
