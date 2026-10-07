import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// Where a notification's evaluation is found (docs/app-ios.md §4, §12-1): in the agenda on hand, else on the
/// server in the month after the notification, cancelled ones included.
@MainActor
@Suite("Router")
struct RouterTests {
    @MainActor
    final class Harness {
        let router: Router
        let agenda: AgendaStore
        let transport: FakeTransport
        let root: URL

        init(responses: [FakeTransport.Scripted]) throws {
            root = FileManager.default.temporaryDirectory.appending(path: "RouterTests-\(UUID().uuidString)")
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: {})]
            )
            let now = AgendaStoreTests.fixedNow
            let zone = AgendaStoreTests.seoul
            agenda = AgendaStore(
                client: client, cache: AgendaCache(root: root), now: { now }, timeZone: { zone }, sleep: { _ in })
            router = Router(client: client, agenda: agenda)
        }

        deinit {
            try? FileManager.default.removeItem(at: root)
        }

        func requests() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path ?? "")" }
        }
    }

    /// 2026-10-06T20:00:00Z: when the fixture's cancellation notification was due.
    static let anchor = Date(timeIntervalSince1970: 1_791_316_800)

    @Test("an evaluation the agenda has is answered without a call, and so is a slot window")
    func cached() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "agenda")])
        await harness.agenda.load(
            weekStarts: [AgendaStoreTests.mondays[1]], user: AgendaStoreTests.user, trigger: .navigation)
        let window = try #require(
            harness.agenda.allItems.compactMap { item -> SlotWindow? in
                if case .slotWindow(let window) = item { return window }
                return nil
            }.first)
        #expect(harness.router.slotWindow(begin: window.beginAt) == window)
        #expect(harness.router.slotWindow(begin: .distantPast) == nil)
        let evaluation = try #require(
            harness.agenda.allItems.compactMap { item -> Evaluation? in
                if case .evaluation(let evaluation) = item { return evaluation }
                return nil
            }.first)
        let found = try await harness.router.evaluation(id: evaluation.id, around: Self.anchor).get()
        #expect(found == evaluation)
        #expect(await harness.requests().count == 1, "the agenda load only")
    }

    @Test("otherwise the server is asked for the day before through the month after, cancelled ones included")
    func fetched() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "evaluations")])
        let found = try await harness.router.evaluation(id: 7199, around: Self.anchor).get()
        #expect(found.id == 7199 && found.status == .cancelled && found.project?.name == "Philosophers")
        let request = try #require(await harness.requests().first)
        #expect(request.hasPrefix("GET /me/evaluations?"))
        let query = request.removingPercentEncoding ?? request
        #expect(query.contains("from=2026-10-05T20:00:00Z"), "\(query)")
        #expect(query.contains("to=2026-11-05T20:00:00Z"), "\(query)")
        #expect(query.contains("include_cancelled=true"), "\(query)")
    }

    @Test("an evaluation the server does not have in the window is not found")
    func notFound() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "evaluations")])
        #expect(await harness.router.evaluation(id: 1, around: Self.anchor) == .failure(.notFound))
    }

    nonisolated static let failureCases: [(FakeTransport.Scripted, APIFailure)] = [
        (.networkFailure, .network),
        (.status(500), .unexpectedResponse(status: 500)),
        (.json(status: 400, fixture: "error-validation"), .validation(["code": "required"])),
    ]

    @Test("the server's failures come back as such", arguments: failureCases)
    func failures(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try Harness(responses: [response])
        #expect(await harness.router.evaluation(id: 7199, around: Self.anchor) == .failure(expected))
    }

    @Test("the pure lookup finds an evaluation among items and nothing else")
    func lookup() throws {
        let agenda = try Fixtures.decode(Components.Schemas.Agenda.self, from: "agenda")
        let items = agenda.items.map(AgendaItem.init)
        let evaluations = items.compactMap { item -> Evaluation? in
            if case .evaluation(let evaluation) = item { return evaluation }
            return nil
        }
        let first = try #require(evaluations.first)
        #expect(Router.evaluation(id: first.id, in: items) == first)
        #expect(Router.evaluation(id: -1, in: items) == nil)
        #expect(Router.evaluation(id: first.id, in: []) == nil)

        // A slot window is found by its start, and only in the agenda on hand.
        let window = try #require(
            items.compactMap { item -> SlotWindow? in
                if case .slotWindow(let window) = item { return window }
                return nil
            }.first)
        #expect(Router.slotWindow(begin: window.beginAt, in: items) == window)
        #expect(Router.slotWindow(begin: window.beginAt.addingTimeInterval(60), in: items) == nil)
        #expect(Router.slotWindow(begin: window.beginAt, in: []) == nil)
    }
}
