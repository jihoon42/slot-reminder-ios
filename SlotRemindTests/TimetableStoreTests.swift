import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The timetable store (docs/app-ios.md §6) against a scripted server: the list, each write and what it does to the
/// list and to the agenda, and how each way a write can fail comes back.
@MainActor
@Suite("TimetableStore")
struct TimetableStoreTests {
    static let user = AgendaStoreTests.user

    @MainActor
    final class Harness {
        let store: TimetableStore
        let agenda: AgendaStore
        let transport: FakeTransport
        let cache: AgendaCache
        let root: URL

        init(responses: [FakeTransport.Scripted]) throws {
            root = FileManager.default.temporaryDirectory.appending(path: "TimetableStoreTests-\(UUID().uuidString)")
            cache = AgendaCache(root: root)
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })]
            )
            let now = AgendaStoreTests.fixedNow
            let zone = AgendaStoreTests.seoul
            agenda = AgendaStore(client: client, cache: cache, now: { now }, timeZone: { zone }, sleep: { _ in })
            store = TimetableStore(client: client, agenda: agenda)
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

    static let fallInput = TimetableInput(
        name: "Fall semester", validFrom: LocalDate(year: 2026, month: 9, day: 1),
        validTo: LocalDate(year: 2026, month: 12, day: 20))

    static let networksInput = TimetableItemInput(
        title: "Networks", color: "#C6EBD2", location: "B102", memo: nil,
        cells: [
            TimetableCellInput(time: CellTime(weekday: 4, startMinute: 570, endMinute: 690), location: nil),
            TimetableCellInput(time: CellTime(weekday: 6, startMinute: 540, endMinute: 630), location: nil),
        ])

    // MARK: - Loading

    @Test("the list is read with the token and converted, in the server's order")
    func load() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "timetables")])
        #expect(harness.store.loadState == .idle)
        await harness.store.load()
        #expect(await harness.paths() == ["GET /me/timetables"])
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")
        #expect(harness.store.loadState == .loaded)
        #expect(harness.store.sets.map(\.id) == [7, 12])
        #expect(harness.store.set(id: 12)?.items.map(\.id) == [31, 32])
        #expect(harness.store.set(id: 99) == nil)
    }

    @Test("a load that fails keeps what was loaded before and says why")
    func loadFails() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .networkFailure, .status(500),
        ])
        await harness.store.load()
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.network))
        #expect(harness.store.sets.count == 2, "still on screen")
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.unexpectedResponse(status: 500)))
    }

    @Test("a 401 is the middleware's: the store changes nothing and goes back to idle")
    func sessionExpired() async throws {
        let harness = try Harness(responses: [.json(status: 401, fixture: "error-unauthorized")])
        await harness.store.load()
        #expect(harness.store.loadState == .idle)
        #expect(harness.store.sets.isEmpty)
    }

    // MARK: - Sets

    @Test("creating a set sends its days as days, puts it in the list in order, and leaves the agenda alone")
    func createSet() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 201, fixture: "timetable-created"),
        ])
        await harness.store.load()
        let input = TimetableInput(
            name: "Part-time job", validFrom: LocalDate(year: 2026, month: 10, day: 7),
            validTo: LocalDate(year: 2027, month: 2, day: 7))
        let result = await harness.store.createSet(input)
        let created = try result.get()
        #expect(created.id == 40 && created.items.isEmpty)
        #expect(harness.store.sets.map(\.id) == [7, 12, 40], "after the two that start earlier")

        let body = try await harness.body(1)
        #expect(body["name"] as? String == "Part-time job")
        #expect(body["valid_from"] as? String == "2026-10-07")
        #expect(body["valid_to"] as? String == "2027-02-07")
        #expect(await harness.paths() == ["GET /me/timetables", "POST /me/timetables"])
        #expect(harness.store.agendaReload == nil, "a new set has no classes: no week changed")
    }

    @Test("changing a set sends all three fields, takes the server's answer and reads the agenda again")
    func updateSet() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 200, fixture: "timetable-renamed"),
            .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.load()
        let input = TimetableInput(
            name: "Autumn semester", validFrom: LocalDate(year: 2026, month: 9, day: 1),
            validTo: LocalDate(year: 2026, month: 12, day: 31))
        let updated = try await harness.store.updateSet(id: 12, input, user: Self.user).get()
        #expect(updated.name == "Autumn semester")
        #expect(updated.validTo == LocalDate(year: 2026, month: 12, day: 31))
        #expect(harness.store.set(id: 12) == updated)
        #expect(harness.store.sets.map(\.id) == [7, 12])
        let body = try await harness.body(1)
        #expect(Set(body.keys) == ["name", "valid_from", "valid_to"])

        await harness.settle()
        #expect(
            await harness.paths() == ["GET /me/timetables", "PATCH /me/timetables/12", "GET /me/agenda"],
            "the agenda, not the sync")
        #expect(harness.agenda.weeks.count == 4)
    }

    @Test("deleting a set takes it off the list and reads the agenda again")
    func deleteSet() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .status(204), .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.load()
        #expect(await harness.store.deleteSet(id: 12, user: Self.user) == nil)
        #expect(harness.store.sets.map(\.id) == [7])
        await harness.settle()
        #expect(await harness.paths() == ["GET /me/timetables", "DELETE /me/timetables/12", "GET /me/agenda"])
    }

    // MARK: - Classes

    @Test("a new class is POSTed with every cell, lands in its set and reaches the agenda")
    func createItem() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 201, fixture: "timetable-item"),
            .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.load()
        let saved = try await harness.store.saveItem(Self.networksInput, id: nil, in: 12, user: Self.user).get()
        #expect(saved.id == 33 && saved.cells.map(\.id) == [304, 305])
        #expect(harness.store.set(id: 12)?.items.map(\.id) == [31, 32, 33])

        let body = try await harness.body(1)
        #expect(body["title"] as? String == "Networks")
        #expect(body["location"] as? String == "B102")
        #expect(body["memo"] == nil, "nil is left out")
        let times = try #require(body["times"] as? [[String: Any]])
        #expect(times.count == 2)
        #expect(times[0]["weekday"] as? Int == 4 && times[0]["start_minute"] as? Int == 570)
        #expect(times[1]["end_minute"] as? Int == 630)

        await harness.settle()
        #expect(
            await harness.paths() == ["GET /me/timetables", "POST /me/timetables/12/items", "GET /me/agenda"])
    }

    @Test("an existing class is PUT whole and replaces the one in the list")
    func replaceItem() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 200, fixture: "timetable-item"),
            .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.load()
        let saved = try await harness.store.saveItem(Self.networksInput, id: 31, in: 12, user: Self.user).get()
        #expect(saved.id == 33, "what the server answered")
        #expect(harness.store.set(id: 12)?.items.map(\.id) == [32, 33], "31 gave way to the answer")
        await harness.settle()
        #expect(
            await harness.paths() == ["GET /me/timetables", "PUT /me/timetables/12/items/31", "GET /me/agenda"])
    }

    @Test("deleting a class takes it out of its set and reads the agenda again")
    func deleteItem() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .status(204), .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.load()
        #expect(await harness.store.deleteItem(id: 31, in: 12, user: Self.user) == nil)
        #expect(harness.store.set(id: 12)?.items.map(\.id) == [32])
        await harness.settle()
        #expect(
            await harness.paths() == ["GET /me/timetables", "DELETE /me/timetables/12/items/31", "GET /me/agenda"])
    }

    // MARK: - Failures

    @Test("a 409 comes back with the cell the server names; the list and the agenda are left alone")
    func overlap() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 409, fixture: "error-overlap"),
        ])
        await harness.store.load()
        let result = await harness.store.saveItem(Self.networksInput, id: nil, in: 12, user: Self.user)
        #expect(result == .failure(.overlap(CellTime(weekday: 4, startMinute: 570, endMinute: 690))))
        #expect(harness.store.set(id: 12)?.items.count == 2)
        #expect(harness.store.agendaReload == nil)
        #expect(await harness.paths().count == 2)
    }

    @Test("a 400 comes back with the fields it names")
    func validation() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 400, fixture: "error-item-validation"),
        ])
        await harness.store.load()
        let result = await harness.store.saveItem(Self.networksInput, id: 31, in: 12, user: Self.user)
        guard case .failure(.validation(let details)) = result else {
            Issue.record("not a validation failure: \(result)")
            return
        }
        #expect(Set(details.keys) == ["title", "times[1]", "times[0].location"])
        #expect(harness.store.agendaReload == nil)
    }

    @Test("a 404 on a save means the list was stale: it is read again, and so is the agenda")
    func notFoundOnSave() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 404, fixture: "error-not-found"),
            .json(status: 200, fixture: "timetables"), .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.load()
        let result = await harness.store.saveItem(Self.networksInput, id: 99, in: 12, user: Self.user)
        #expect(result == .failure(.notFound))
        await harness.settle()
        #expect(
            await harness.paths() == [
                "GET /me/timetables", "PUT /me/timetables/12/items/99", "GET /me/timetables", "GET /me/agenda",
            ])
        #expect(harness.store.loadState == .loaded)
    }

    @Test("deleting what is already gone counts as deleted; the list is read again")
    func notFoundOnDelete() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "timetables"), .json(status: 404, fixture: "error-not-found"),
            .json(status: 200, fixture: "timetables"), .json(status: 200, fixture: "agenda-empty"),
            .json(status: 404, fixture: "error-not-found"), .json(status: 200, fixture: "timetables"),
            .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.load()
        #expect(await harness.store.deleteItem(id: 99, in: 12, user: Self.user) == nil)
        await harness.settle()
        #expect(await harness.store.deleteSet(id: 99, user: Self.user) == nil)
        await harness.settle()
        #expect(await harness.paths().filter { $0 == "GET /me/timetables" }.count == 3)
    }

    @Test(
        "no network and a 5xx come back as such, with nothing changed",
        arguments: [
            (FakeTransport.Scripted.networkFailure, APIFailure.network),
            (.status(500), .unexpectedResponse(status: 500)),
            (.status(503), .serviceUnavailable),
        ]
    )
    func otherFailures(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "timetables"), response, response])
        await harness.store.load()
        #expect(await harness.store.createSet(Self.fallInput) == .failure(expected))
        #expect(await harness.store.deleteSet(id: 12, user: Self.user) == expected)
        #expect(harness.store.sets.count == 2)
        #expect(harness.store.agendaReload == nil)
    }

    // MARK: - Session

    @Test("reset forgets the list")
    func reset() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "timetables")])
        await harness.store.load()
        harness.store.reset()
        #expect(harness.store.sets.isEmpty)
        #expect(harness.store.loadState == .idle)
    }

    @Test("a load that comes back after a reset is dropped")
    func resetDuringLoad() async throws {
        let gate = GatedTransport(FakeTransport([.json(status: 200, fixture: "timetables")]))
        let client = Client(
            serverURL: try #require(URL(string: "https://api.example.com/v1")),
            configuration: APIClientFactory.configuration, transport: gate,
            middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })])
        let root = FileManager.default.temporaryDirectory.appending(path: "TimetableStoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let agenda = AgendaStore(client: client, cache: AgendaCache(root: root))
        let store = TimetableStore(client: client, agenda: agenda)

        let loading = Task { await store.load() }
        #expect(await eventually { store.loadState == .loading })
        store.reset()
        await gate.open()
        await loading.value
        #expect(store.sets.isEmpty, "the answer to a load from before the reset is not kept")
        #expect(store.loadState == .idle)
    }

    @Test("a logout or another account forgets the list; the same user with a new profile keeps it")
    func sessionUserChanges() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "timetables")])
        await harness.store.load()
        let renamed = User(
            id: Self.user.id, login: Self.user.login, displayName: "New Name", imageURL: nil, campusID: 78,
            timeZoneIdentifier: "Europe/Paris", locale: .fr, isDemo: false, createdAt: AgendaStoreTests.fixedNow)
        harness.store.sessionUserChanged(from: Self.user, to: renamed)
        #expect(harness.store.sets.count == 2)
        harness.store.sessionUserChanged(from: nil, to: Self.user)
        #expect(harness.store.sets.count == 2, "a login loads nothing here: the tab does when it is entered")

        let other = User(
            id: 654_321, login: "student2", displayName: nil, imageURL: nil, campusID: 78,
            timeZoneIdentifier: "Asia/Seoul", locale: .en, isDemo: false, createdAt: AgendaStoreTests.fixedNow)
        harness.store.sessionUserChanged(from: Self.user, to: other)
        #expect(harness.store.sets.isEmpty)

        await harness.store.load()
        #expect(harness.store.loadState == .failed(.unexpectedResponse(status: nil)), "nothing left to answer")
        harness.store.sessionUserChanged(from: other, to: nil)
        #expect(harness.store.loadState == .idle)
    }
}

/// A server that holds every request until it is told to answer: for what a store does with an answer that arrives
/// after a reset.
actor GatedTransport: ClientTransport {
    private let inner: FakeTransport
    /// Which requests wait at the gate; the others go straight through.
    private let gating: @Sendable (HTTPRequest) -> Bool
    private var waiting: [CheckedContinuation<Void, Never>] = []
    var isOpen = false

    init(_ inner: FakeTransport, gating: @escaping @Sendable (HTTPRequest) -> Bool = { _ in true }) {
        self.inner = inner
        self.gating = gating
    }

    /// Lets every request through, the ones waiting and the ones to come.
    func open() {
        isOpen = true
        for continuation in waiting {
            continuation.resume()
        }
        waiting = []
    }

    /// The requests that went through, as "METHOD /path".
    func recorded() async -> [String] {
        await inner.recorded.map { "\($0.method.rawValue) \($0.path?.split(separator: "?").first ?? "")" }
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        if !isOpen, gating(request) {
            await withCheckedContinuation { waiting.append($0) }
        }
        return try await inner.send(request, body: body, baseURL: baseURL, operationID: operationID)
    }
}
