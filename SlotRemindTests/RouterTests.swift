import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// Where a notification's evaluation is found (docs/app-ios.md §4, §12-1): in the agenda on hand, else on the
/// server in the month after the notification, cancelled ones included. A slot reminder's window is the one in the
/// agenda on hand overlapping the reminder's range, as what remains of it now.
@MainActor
@Suite("Router")
struct RouterTests {
    @MainActor
    final class Harness {
        let router: Router
        let agenda: AgendaStore
        let transport: FakeTransport
        let root: URL

        init(responses: [FakeTransport.Scripted], exams: [Exam] = []) throws {
            root = FileManager.default.temporaryDirectory.appending(path: "RouterTests-\(UUID().uuidString)")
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
            router = Router(client: client, agenda: agenda, examsOnHand: { exams }, now: { now }, timeZone: { zone })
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
        // The week's Wednesday window is under way at the pinned noon (11:30–12:30 KST): what the router answers
        // is the half that is left, not the window as the agenda holds it. Tuesday's is over: nothing to open.
        let windows = harness.agenda.allItems.compactMap { item -> SlotWindow? in
            if case .slotWindow(let window) = item { return window }
            return nil
        }
        let underWay = try #require(windows.first { $0.beginAt == Date(timeIntervalSince1970: 1_791_340_200) })
        let over = try #require(windows.first { $0.beginAt == Date(timeIntervalSince1970: 1_791_266_400) })
        let remaining = try #require(
            underWay.remaining(after: AgendaStoreTests.fixedNow, in: AgendaStoreTests.seoul))
        #expect(remaining.beginAt == AgendaStoreTests.fixedNow && remaining.chunkCount == 2)
        #expect(harness.router.slotWindow(begin: underWay.beginAt, end: underWay.endAt) == remaining)
        #expect(harness.router.slotWindow(begin: underWay.beginAt, end: nil) == remaining, "the first chunk overlaps")
        #expect(harness.router.slotWindow(begin: over.beginAt, end: over.endAt) == nil, "over: a plain row")
        #expect(harness.router.slotWindow(begin: .distantPast, end: nil) == nil)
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

        // A slot window is found by overlap with the reminder's range, and only in the agenda on hand.
        let window = try #require(
            items.compactMap { item -> SlotWindow? in
                if case .slotWindow(let window) = item { return window }
                return nil
            }.first)
        #expect(Router.slotWindow(overlapping: window.beginAt, window.endAt, in: items) == window)
        #expect(Router.slotWindow(overlapping: window.beginAt.addingTimeInterval(60), nil, in: items) == window)
        #expect(Router.slotWindow(overlapping: window.endAt, nil, in: items) == nil, "ends where the range begins")
        #expect(Router.slotWindow(overlapping: window.beginAt, window.endAt, in: []) == nil)
    }

    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: seoul).date(from: components) ?? .distantPast
    }

    static func window(_ begin: Date, _ end: Date) -> SlotWindow {
        SlotWindow(
            beginAt: begin, endAt: end, chunkCount: Int(end.timeIntervalSince(begin)) / SlotWindow.chunkSeconds,
            conflicts: [])
    }

    @Test("a reminder's range finds the window the agenda has now: cut at its start, or the first of two that overlap")
    func overlappingWindows() {
        // The reminder was planned for 10:00–11:00; the agenda's window has since begun at 10:15.
        let cut = Self.window(Self.at(7, 10, 15), Self.at(7, 11, 0))
        #expect(Router.slotWindow(overlapping: Self.at(7, 10, 0), Self.at(7, 11, 0), in: [.slotWindow(cut)]) == cut)
        // Two windows overlap the range: the one that starts first.
        let earlier = Self.window(Self.at(7, 9, 30), Self.at(7, 10, 30))
        let later = Self.window(Self.at(7, 10, 30), Self.at(7, 11, 30))
        let items: [AgendaItem] = [.slotWindow(later), .slotWindow(earlier)]
        #expect(Router.slotWindow(overlapping: Self.at(7, 10, 0), Self.at(7, 11, 0), in: items) == earlier)
        #expect(Router.slotWindow(overlapping: Self.at(7, 10, 30), Self.at(7, 11, 0), in: items) == later)
        // Half-open: a window that ends where the range begins, or begins where it ends, is not the one.
        #expect(
            Router.slotWindow(overlapping: Self.at(7, 10, 30), Self.at(7, 11, 0), in: [.slotWindow(earlier)]) == nil)
        #expect(Router.slotWindow(overlapping: Self.at(7, 9, 0), Self.at(7, 9, 30), in: [.slotWindow(earlier)]) == nil)
    }

    @Test("a route resolves to what the Week tab shows: an item, a time, a week, a login, or nothing")
    func resolve() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "agenda"), .json(status: 200, fixture: "evaluations"), .networkFailure,
        ])
        await harness.agenda.load(
            weekStarts: [AgendaStoreTests.mondays[1]], user: AgendaStoreTests.user, trigger: .navigation)
        let evaluation = try #require(
            harness.agenda.allItems.compactMap { item -> Evaluation? in
                if case .evaluation(let evaluation) = item { return evaluation }
                return nil
            }.first)
        #expect(
            await harness.router.resolve(.evaluation(id: evaluation.id), around: Self.anchor)
                == .item(.evaluation(evaluation)), "from the agenda on hand")
        let fetched = await harness.router.resolve(.evaluation(id: 7199), around: Self.anchor)
        guard case .item(.evaluation(let cancelled)) = fetched else {
            Issue.record("expected the server's cancelled evaluation, got \(fetched)")
            return
        }
        #expect(cancelled.id == 7199 && cancelled.status == .cancelled)
        #expect(await harness.router.resolve(.evaluation(id: 1), around: Self.anchor) == .failed(.network))

        // The window under way at the pinned noon resolves to what remains of it; the one that is over, to its time.
        let windows = harness.agenda.allItems.compactMap { item -> SlotWindow? in
            if case .slotWindow(let window) = item { return window }
            return nil
        }
        let underWay = try #require(windows.first { $0.beginAt == Date(timeIntervalSince1970: 1_791_340_200) })
        let over = try #require(windows.first { $0.beginAt == Date(timeIntervalSince1970: 1_791_266_400) })
        let remaining = try #require(underWay.remaining(after: AgendaStoreTests.fixedNow, in: AgendaStoreTests.seoul))
        #expect(
            await harness.router.resolve(.slotWindow(begin: underWay.beginAt, end: underWay.endAt), around: Self.anchor)
                == .item(.slotWindow(remaining)))
        #expect(
            await harness.router.resolve(.slotWindow(begin: over.beginAt, end: over.endAt), around: Self.anchor)
                == .time(over.beginAt))
        let day = LocalDate(year: 2026, month: 10, day: 13)
        #expect(
            await harness.router.resolve(.day(day), around: Self.anchor)
                == .week(day.startOfDay(in: AgendaStoreTests.seoul)))
        #expect(await harness.router.resolve(.login, around: Self.anchor) == .login)
        #expect(await harness.router.resolve(.week, around: Self.anchor) == .weekTab)
        #expect(await harness.requests().count == 3, "the agenda, one evaluation lookup, one failed lookup")
    }

    @Test("an evaluation the server does not have resolves to not found")
    func resolveNotFound() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "evaluations")])
        #expect(await harness.router.resolve(.evaluation(id: 1), around: Self.anchor) == .notFound)
    }

    @Test("what the router hands out is what remains of the window: cut at the quarter hour, nil once it is over")
    func remainingWindows() {
        let window = Self.window(Self.at(7, 10, 0), Self.at(7, 11, 0))
        let items: [AgendaItem] = [.slotWindow(window)]
        let range = (Self.at(7, 10, 0), Self.at(7, 11, 0))
        let early = Router.remainingSlotWindow(
            begin: range.0, end: range.1, in: items, now: Self.at(7, 9, 0), timeZone: Self.seoul)
        #expect(early == window, "in the future: whole")
        let underWay = Router.remainingSlotWindow(
            begin: range.0, end: range.1, in: items, now: Self.at(7, 10, 20), timeZone: Self.seoul)
        #expect(underWay?.beginAt == Self.at(7, 10, 30) && underWay?.chunkCount == 2)
        let over = Router.remainingSlotWindow(
            begin: range.0, end: range.1, in: items, now: Self.at(7, 11, 0), timeZone: Self.seoul)
        #expect(over == nil, "nothing left to book: a plain row")
        let gone = Router.remainingSlotWindow(
            begin: range.0, end: range.1, in: [], now: Self.at(7, 9, 0), timeZone: Self.seoul)
        #expect(gone == nil, "booked or closed: not in the agenda")
    }

    // MARK: - Exams (1.1)

    static let examOnHand = Exam(
        id: 7302, name: "Exam Rank 03", beginAt: Date(timeIntervalSince1970: 1_792_649_600),
        endAt: Date(timeIntervalSince1970: 1_792_664_000), location: nil, campusID: nil, conflicts: [],
        openSlotWindows: [])

    @Test("an exam the Home tab has on hand is answered without a call")
    func examOnHand() async throws {
        let harness = try Harness(responses: [], exams: [Self.examOnHand])
        #expect(try await harness.router.exam(id: 7302, around: Self.anchor).get() == Self.examOnHand)
        #expect(await harness.router.resolve(.exam(id: 7302), around: Self.anchor) == .exam(Self.examOnHand))
        #expect(await harness.requests().isEmpty)
    }

    @Test("otherwise the server is asked for the day before through the month after, and the exam picked by id")
    func examFetched() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "exams")])
        let found = try await harness.router.exam(id: 7301, around: Self.anchor).get()
        #expect(found.name == "Exam Rank 02" && found.hasConflict && found.hasOpenSlots)
        let request = try #require(await harness.requests().first)
        #expect(request.hasPrefix("GET /me/exams?"))
        let query = request.removingPercentEncoding ?? request
        #expect(query.contains("from=2026-10-05T20:00:00Z"), "\(query)")
        #expect(query.contains("to=2026-11-05T20:00:00Z"), "\(query)")
    }

    @Test("an exam the server does not list is not found; the failures come back as such")
    func examFailures() async throws {
        let missing = try Harness(responses: [.json(status: 200, fixture: "exams")])
        #expect(await missing.router.resolve(.exam(id: 1), around: Self.anchor) == .notFound)
        let offline = try Harness(responses: [.networkFailure])
        #expect(await offline.router.resolve(.exam(id: 7301), around: Self.anchor) == .failed(.network))
        let broken = try Harness(responses: [.status(503)])
        #expect(await broken.router.resolve(.exam(id: 7301), around: Self.anchor) == .failed(.serviceUnavailable))
        let disabled = try Harness(responses: [.json(status: 200, fixture: "exams-disabled")])
        #expect(await disabled.router.resolve(.exam(id: 7301), around: Self.anchor) == .notFound)
    }
}
