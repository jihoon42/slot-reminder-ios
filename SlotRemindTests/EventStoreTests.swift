import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The event store (docs/app-ios.md §6) against a scripted server: each write, what it sends, what it does to the
/// agenda, and how each way a write can fail comes back.
@MainActor
@Suite("EventStore")
struct EventStoreTests {
    static let user = AgendaStoreTests.user

    @MainActor
    final class Harness {
        let store: EventStore
        let agenda: AgendaStore
        let transport: FakeTransport
        let root: URL

        init(responses: [FakeTransport.Scripted]) throws {
            root = FileManager.default.temporaryDirectory.appending(path: "EventStoreTests-\(UUID().uuidString)")
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })]
            )
            let now = AgendaStoreTests.fixedNow
            let zone = AgendaStoreTests.seoul
            agenda = AgendaStore(
                client: client, cache: AgendaCache(root: root), now: { now }, timeZone: { zone }, sleep: { _ in })
            store = EventStore(client: client, agenda: agenda)
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
        }

        func paths() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path?.split(separator: "?").first ?? "")" }
        }

        /// The JSON body of the nth recorded request.
        func body(_ index: Int) async throws -> [String: Any] {
            let recorded = await transport.recorded
            let data = try #require(recorded[index].body)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }

        /// Waits for the agenda reload a write started.
        func settle() async {
            await store.agendaReload?.value
        }
    }

    /// Sunday 2026-10-11 13:15–14:15 KST.
    static let timedInput = PersonalEventInput(
        title: "Board games", startsAt: Date(timeIntervalSince1970: 1_791_692_100),
        endsAt: Date(timeIntervalSince1970: 1_791_695_700), isAllDay: false, location: "Cluster 1", memo: nil,
        color: "#F4D2EE")

    /// Wednesday 2026-10-07, all day in Seoul.
    static let allDayInput = PersonalEventInput(
        title: "Dentist", startsAt: Date(timeIntervalSince1970: 1_791_298_800),
        endsAt: Date(timeIntervalSince1970: 1_791_385_200), isAllDay: true, location: nil, memo: "Check-up",
        color: nil)

    // MARK: - Writes

    @Test("a new event is POSTed whole — all_day said even when false, empty texts left out — and reaches the agenda")
    func create() async throws {
        let harness = try Harness(responses: [
            .json(status: 201, fixture: "event-created"), .json(status: 200, fixture: "agenda-empty"),
        ])
        let created = try await harness.store.create(Self.timedInput, user: Self.user).get()
        #expect(created.id == 501 && created.title == "Board games" && !created.isAllDay)
        #expect(created.location == "Cluster 1" && created.memo == nil)

        let body = try await harness.body(0)
        #expect(body["title"] as? String == "Board games")
        #expect(body["starts_at"] as? String == "2026-10-11T04:15:00Z")
        #expect(body["ends_at"] as? String == "2026-10-11T05:15:00Z")
        #expect(body["all_day"] as? Bool == false, "always said: the server reads a missing one as false")
        #expect(body["location"] as? String == "Cluster 1")
        #expect(body["memo"] == nil && body["color"] as? String == "#F4D2EE")

        await harness.settle()
        #expect(await harness.paths() == ["POST /me/events", "GET /me/agenda"], "the agenda, not the sync")
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")
        #expect(harness.agenda.weeks.count == 4)
    }

    @Test("a change is PATCHed whole, with the server's midnights for an all-day event, and reaches the agenda")
    func update() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "event-updated"), .json(status: 200, fixture: "agenda-empty"),
        ])
        let updated = try await harness.store.update(id: 201, Self.allDayInput, user: Self.user).get()
        #expect(updated.id == 201 && updated.isAllDay && updated.memo == "Check-up")

        let body = try await harness.body(0)
        #expect(Set(body.keys) == ["title", "starts_at", "ends_at", "all_day", "memo"])
        #expect(body["all_day"] as? Bool == true)
        #expect(body["starts_at"] as? String == "2026-10-06T15:00:00Z", "Seoul midnight")
        #expect(body["ends_at"] as? String == "2026-10-07T15:00:00Z")

        await harness.settle()
        #expect(await harness.paths() == ["PATCH /me/events/201", "GET /me/agenda"])
    }

    @Test("a deletion answers nil and reads the agenda again")
    func delete() async throws {
        let harness = try Harness(responses: [.status(204), .json(status: 200, fixture: "agenda-empty")])
        #expect(await harness.store.delete(id: 201, user: Self.user) == nil)
        await harness.settle()
        #expect(await harness.paths() == ["DELETE /me/events/201", "GET /me/agenda"])
    }

    // MARK: - Failures

    @Test("a 400 comes back with the fields it names; the agenda is left alone")
    func validation() async throws {
        let harness = try Harness(responses: [.json(status: 400, fixture: "error-event-validation")])
        let result = await harness.store.create(Self.timedInput, user: Self.user)
        guard case .failure(.validation(let details)) = result else {
            Issue.record("not a validation failure: \(result)")
            return
        }
        #expect(Set(details.keys) == ["title", "ends_at", "location"])
        #expect(harness.store.agendaReload == nil)
        #expect(await harness.paths().count == 1)
    }

    @Test("a 400 on the all-day bounds names all_day")
    func allDayRefused() async throws {
        let harness = try Harness(responses: [.json(status: 400, fixture: "error-event-all-day")])
        let result = await harness.store.update(id: 201, Self.allDayInput, user: Self.user)
        #expect(
            result
                == .failure(
                    .validation(["all_day": "an all-day event must start and end at local midnight (Asia/Seoul)"])))
    }

    @Test("a 404 on a change means the event is gone: it is said, and the agenda is read again so the grid drops it")
    func notFoundOnUpdate() async throws {
        let harness = try Harness(responses: [
            .json(status: 404, fixture: "error-not-found"), .json(status: 200, fixture: "agenda-empty"),
        ])
        let result = await harness.store.update(id: 99, Self.timedInput, user: Self.user)
        #expect(result == .failure(.notFound))
        await harness.settle()
        #expect(await harness.paths() == ["PATCH /me/events/99", "GET /me/agenda"])
    }

    @Test("deleting what is already gone counts as deleted; the agenda is read again")
    func notFoundOnDelete() async throws {
        let harness = try Harness(responses: [
            .json(status: 404, fixture: "error-not-found"), .json(status: 200, fixture: "agenda-empty"),
        ])
        #expect(await harness.store.delete(id: 99, user: Self.user) == nil)
        await harness.settle()
        #expect(await harness.paths() == ["DELETE /me/events/99", "GET /me/agenda"])
    }

    nonisolated static let otherFailureCases: [(FakeTransport.Scripted, APIFailure)] = [
        (.networkFailure, .network),
        (.status(500), .unexpectedResponse(status: 500)),
        (.status(503), .serviceUnavailable),
    ]

    @Test("no network and a 5xx come back as such, with nothing read again", arguments: otherFailureCases)
    func otherFailures(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try Harness(responses: [response, response, response])
        #expect(await harness.store.create(Self.timedInput, user: Self.user) == .failure(expected))
        #expect(await harness.store.update(id: 201, Self.timedInput, user: Self.user) == .failure(expected))
        #expect(await harness.store.delete(id: 201, user: Self.user) == expected)
        #expect(harness.store.agendaReload == nil)
        #expect(await harness.paths().count == 3)
    }

    // MARK: - Session

    @Test("a write that comes back after a logout or another account changes nothing")
    func resetDuringWrite() async throws {
        let gate = GatedTransport(FakeTransport([.json(status: 201, fixture: "event-created")]))
        let client = Client(
            serverURL: try #require(URL(string: "https://api.example.com/v1")),
            configuration: APIClientFactory.configuration, transport: gate,
            middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })])
        let root = FileManager.default.temporaryDirectory.appending(path: "EventStoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let agenda = AgendaStore(client: client, cache: AgendaCache(root: root))
        let store = EventStore(client: client, agenda: agenda)

        let writing = Task { await store.create(Self.timedInput, user: Self.user) }
        try await Task.sleep(for: .milliseconds(50))
        let other = User(
            id: 654_321, login: "student2", displayName: nil, imageURL: nil, campusID: 78,
            timeZoneIdentifier: "Asia/Seoul", locale: .en, isDemo: false, createdAt: AgendaStoreTests.fixedNow)
        store.sessionUserChanged(from: Self.user, to: other)
        await gate.open()
        #expect(await writing.value == .failure(.sessionExpired))
        #expect(store.agendaReload == nil, "the agenda of the account that is gone is not read")

        // The same user with a new profile, or a login, forgets nothing.
        store.sessionUserChanged(from: other, to: other)
        store.sessionUserChanged(from: nil, to: other)
    }
}
