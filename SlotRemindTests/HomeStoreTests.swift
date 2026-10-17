import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The Home tab's store (docs/app-ios.md §6) against a scripted server: both reads at once with their queries, one
/// failing while the other answers, both failing, what a logout forgets, and a late answer. The two reads reach
/// the server in either order (CI's runner had the exams first, 2026-10-17), so every answer is scripted for its
/// operation (`answers`).
@MainActor
@Suite("HomeStore")
struct HomeStoreTests {
    nonisolated static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// Wednesday 2026-10-07 12:00 KST.
    nonisolated static let now = Date(timeIntervalSince1970: 1_791_342_000)

    @MainActor
    final class Harness {
        let store: HomeStore
        let transport: FakeTransport

        init(responses: [FakeTransport.Scripted]) throws {
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })]
            )
            store = HomeStore(client: client, now: { HomeStoreTests.now }, timeZone: { HomeStoreTests.seoul })
        }

        /// The recorded requests, method and path with the query; sorted, as the two go out at once.
        func requests() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path ?? "")" }.sorted()
        }
    }

    /// The two answers of one `load()`, each held for its own read.
    static func answers(logtime: FakeTransport.Scripted, exams: FakeTransport.Scripted) -> [FakeTransport.Scripted] {
        [.forOperation("getLogtime", logtime), .forOperation("listExams", exams)]
    }

    @Test("both reads go out at once: the month without a parameter, the exams for today through sixty days")
    func load() async throws {
        let harness = try Harness(
            responses: Self.answers(
                logtime: .json(status: 200, fixture: "logtime"), exams: .json(status: 200, fixture: "exams")))
        await harness.store.load()
        #expect(harness.store.loadState == .loaded && harness.store.isFirstLoadOver)
        #expect(harness.store.logtime?.countedSeconds == 135_000)
        #expect(harness.store.exams?.items.map(\.id) == [7301, 7302])
        #expect(harness.store.examsOnHand.map(\.id) == [7301, 7302])
        let requests = await harness.requests()
        #expect(requests.count == 2)
        #expect(requests.contains("GET /me/logtime"), "\(requests)")
        let exams = try #require(requests.first { $0.hasPrefix("GET /me/exams?") })
        let query = exams.removingPercentEncoding ?? exams
        // Today 00:00 KST is 2026-10-06T15:00:00Z; sixty days on is 2026-12-05T15:00:00Z.
        #expect(query.contains("from=2026-10-06T15:00:00Z"), "\(query)")
        #expect(query.contains("to=2026-12-05T15:00:00Z"), "\(query)")
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")
    }

    @Test("the exam range is sixty days from today's local midnight")
    func examRange() {
        let range = HomeStore.examRange(now: Self.now, timeZone: Self.seoul)
        #expect(range.lowerBound == Date(timeIntervalSince1970: 1_791_298_800))
        #expect(range.upperBound == Date(timeIntervalSince1970: 1_796_482_800))
    }

    @Test("an account the mirrors are off for loads as such: enabled false, nothing listed")
    func disabled() async throws {
        let harness = try Harness(
            responses: Self.answers(
                logtime: .json(status: 200, fixture: "logtime-disabled"),
                exams: .json(status: 200, fixture: "exams-disabled")))
        await harness.store.load()
        #expect(harness.store.loadState == .loaded)
        #expect(harness.store.logtime?.isEnabled == false && harness.store.exams?.isEnabled == false)
    }

    @Test("a month that cannot be read is an unexpected answer; the exams still arrive")
    func badMonth() async throws {
        let harness = try Harness(
            responses: Self.answers(
                logtime: .json(status: 200, fixture: "logtime-bad-month"), exams: .json(status: 200, fixture: "exams")))
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.unexpectedResponse(status: 200)))
        #expect(harness.store.logtime == nil && harness.store.exams?.items.count == 2)
        #expect(harness.store.isFirstLoadOver)
    }

    @Test("one read failing keeps the other's answer and what was loaded before; both failing says the first")
    func failures() async throws {
        let harness = try Harness(
            responses: Self.answers(
                logtime: .json(status: 200, fixture: "logtime"), exams: .json(status: 200, fixture: "exams"))
                + Self.answers(logtime: .networkFailure, exams: .json(status: 200, fixture: "exams-empty"))
                + Self.answers(logtime: .status(500), exams: .networkFailure))
        await harness.store.load()
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.network))
        #expect(harness.store.logtime?.countedSeconds == 135_000, "the month from before stays")
        #expect(harness.store.exams?.items.isEmpty == true, "the exams came through")
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.unexpectedResponse(status: 500)))
        #expect(harness.store.logtime != nil && harness.store.exams != nil)
    }

    @Test("a 503 is the server saying it cannot")
    func serviceUnavailable() async throws {
        let harness = try Harness(responses: Self.answers(logtime: .status(503), exams: .status(503)))
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.serviceUnavailable))
        #expect(harness.store.logtime == nil && harness.store.exams == nil)
    }

    @Test("a logout forgets everything; an answer that comes back after it changes nothing")
    func reset() async throws {
        let gate = GatedTransport(
            FakeTransport(
                Self.answers(
                    logtime: .json(status: 200, fixture: "logtime"), exams: .json(status: 200, fixture: "exams"))))
        let client = Client(
            serverURL: try #require(URL(string: "https://api.example.com/v1")),
            configuration: APIClientFactory.configuration, transport: gate,
            middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })])
        let store = HomeStore(client: client, now: { Self.now }, timeZone: { Self.seoul })
        let loading = Task { await store.load() }
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.loadState == .loading && !store.isFirstLoadOver)
        store.sessionUserChanged(from: AgendaStoreTests.user, to: nil)
        #expect(store.loadState == .idle)
        await gate.open()
        await loading.value
        #expect(store.loadState == .idle && store.logtime == nil && store.exams == nil, "the late answers are dropped")
        // The same user's profile refreshed: nothing is forgotten.
        let harness = try Harness(
            responses: Self.answers(
                logtime: .json(status: 200, fixture: "logtime"), exams: .json(status: 200, fixture: "exams")))
        await harness.store.load()
        harness.store.sessionUserChanged(from: AgendaStoreTests.user, to: AgendaStoreTests.user)
        #expect(harness.store.loadState == .loaded && harness.store.logtime != nil)
        harness.store.sessionUserChanged(from: AgendaStoreTests.user, to: AgendaStoreTests.demo)
        #expect(harness.store.loadState == .idle && harness.store.exams == nil)
    }
}
