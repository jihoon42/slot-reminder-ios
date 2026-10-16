import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// Where a deep link leads (docs/app-ios.md §4, §12-1). A notification names an evaluation by id and nothing more —
/// a row of the history now, a push in step 6 — and there is no call for one evaluation, so it is looked for in the
/// agenda on hand first and then on the server, in the month after the notification was due (the evaluation it
/// announces is ahead of it, and 42 books at most a few weeks out). Cancelled evaluations are asked for too: the
/// notification of a cancellation should open the evaluation it is about, which the agenda no longer has. A slot
/// reminder names its window by the range it had when the reminder was planned; the window overlapping that range
/// is opened from the agenda on hand only, as what remains of it now (`SlotWindow.remaining`). An exam (1.1) is
/// looked for among the exams the Home tab has on hand, then on the server the same way as an evaluation.
/// `resolve` is the one path for all: a route (`PushRoute`) in, what to show out.
@MainActor
@Observable
final class Router {
    /// What a route leads to (docs/app-ios.md §5.3).
    enum Resolution: Equatable, Sendable {
        /// The item's detail sheet, in its week.
        case item(AgendaItem)
        /// The exam's detail sheet, on the Home tab (1.1).
        case exam(Exam)
        /// The evaluation is not on the server any more (or never was in the month after the notification).
        case notFound
        case failed(APIFailure)
        /// A window the agenda no longer has, or nothing of which can be booked: the week of `date`, scrolled to it.
        case time(Date)
        /// The week with `date` in it, at the first scroll position.
        case week(Date)
        /// Sign in to 42 again, as from the paused-sync banner.
        case login
        /// Nothing beyond the Week tab.
        case weekTab
    }

    /// How far around the notification's time the server is asked, when the agenda does not have the evaluation.
    nonisolated static let lookBehind: TimeInterval = 24 * 3600
    nonisolated static let lookAhead: TimeInterval = 30 * 24 * 3600

    @ObservationIgnored private let client: Client
    @ObservationIgnored private let agenda: AgendaStore
    @ObservationIgnored private let examsOnHand: @MainActor () -> [Exam]
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let timeZone: @Sendable () -> TimeZone

    /// - Parameters:
    ///   - examsOnHand: the exams the Home tab has loaded (`HomeStore.examsOnHand`), looked in before the server.
    ///   - now: the clock, for what remains of a slot window; tests pin it.
    ///   - timeZone: the display zone, where the quarter hours of the cut are; `TimeZone.current` in the app.
    init(
        client: Client, agenda: AgendaStore, examsOnHand: @escaping @MainActor () -> [Exam] = { [] },
        now: @escaping @Sendable () -> Date = { Date() }, timeZone: @escaping @Sendable () -> TimeZone = { .current }
    ) {
        self.client = client
        self.agenda = agenda
        self.examsOnHand = examsOnHand
        self.now = now
        self.timeZone = timeZone
    }

    /// Where a route leads: the one path a tapped push and a tapped history row take (docs/app-ios.md §4, §5.3).
    /// `anchor` is when the notification was due — now for a push, `scheduled_for` for a row — and bounds the
    /// server lookup of an evaluation.
    func resolve(_ route: PushRoute, around anchor: Date) async -> Resolution {
        switch route {
        case .evaluation(let id):
            switch await evaluation(id: id, around: anchor) {
            case .success(let evaluation): return .item(.evaluation(evaluation))
            case .failure(.notFound): return .notFound
            case .failure(let failure): return .failed(failure)
            }
        case .slotWindow(let begin, let end):
            if let window = slotWindow(begin: begin, end: end) {
                return .item(.slotWindow(window))
            }
            return .time(begin)
        case .exam(let id):
            switch await exam(id: id, around: anchor) {
            case .success(let exam): return .exam(exam)
            case .failure(.notFound): return .notFound
            case .failure(let failure): return .failed(failure)
            }
        case .day(let day):
            return .week(day.startOfDay(in: timeZone()))
        case .login:
            return .login
        case .week:
            return .weekTab
        }
    }

    /// The evaluation a notification is about. `.notFound` when the server has no such evaluation in the window.
    func evaluation(id: Int64, around anchor: Date) async -> Result<Evaluation, APIFailure> {
        if let cached = Self.evaluation(id: id, in: agenda.allItems) {
            return .success(cached)
        }
        let query = Operations.listEvaluations.Input.Query(
            from: anchor.addingTimeInterval(-Self.lookBehind), to: anchor.addingTimeInterval(Self.lookAhead),
            include_cancelled: true)
        do {
            switch try await client.listEvaluations(.init(query: query)) {
            case .ok(let ok):
                let evaluations = try ok.body.json.map(Evaluation.init)
                guard let found = evaluations.first(where: { $0.id == id }) else { return .failure(.notFound) }
                return .success(found)
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            return .failure(APIFailure(thrown: error))
        }
    }

    /// The exam a notification is about (1.1): among the exams on hand, else on the server in the same window as
    /// an evaluation — the exam it announces is ahead of it. `.notFound` when the server has no such exam there.
    func exam(id: Int64, around anchor: Date) async -> Result<Exam, APIFailure> {
        if let onHand = examsOnHand().first(where: { $0.id == id }) {
            return .success(onHand)
        }
        let query = Operations.listExams.Input.Query(
            from: anchor.addingTimeInterval(-Self.lookBehind), to: anchor.addingTimeInterval(Self.lookAhead))
        do {
            switch try await client.listExams(.init(query: query)) {
            case .ok(let ok):
                let exams = ExamList(try ok.body.json).items
                guard let found = exams.first(where: { $0.id == id }) else { return .failure(.notFound) }
                return .success(found)
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            return .failure(APIFailure(thrown: error))
        }
    }

    /// What remains now of the open slot window a slot reminder is about — the one in the agenda on hand that
    /// overlaps the reminder's `[begin, end)`. nil when the agenda has no such window (it was booked or closed) or
    /// nothing of it can still be booked. Nothing is asked of the server.
    func slotWindow(begin: Date, end: Date?) -> SlotWindow? {
        Self.remainingSlotWindow(begin: begin, end: end, in: agenda.allItems, now: now(), timeZone: timeZone())
    }

    /// `slotWindow(overlapping:_:in:)` cut to what remains of it at `now` (`SlotWindow.remaining`).
    nonisolated static func remainingSlotWindow(
        begin: Date, end: Date?, in items: [AgendaItem], now: Date, timeZone: TimeZone
    ) -> SlotWindow? {
        slotWindow(overlapping: begin, end, in: items)?.remaining(after: now, in: timeZone)
    }

    /// The slot window among `items` that overlaps `[begin, end)` — the range a reminder carries — and starts
    /// first when several do. A window is matched by overlap, not by its start: the agenda's copy may begin later
    /// than the reminder's (a chunk that has begun is cut away, or the intra shortened it) or have been merged with
    /// a neighbour. Without `end` the range is the reminder's first chunk.
    nonisolated static func slotWindow(overlapping begin: Date, _ end: Date?, in items: [AgendaItem]) -> SlotWindow? {
        let end = end ?? begin.addingTimeInterval(TimeInterval(SlotWindow.chunkSeconds))
        var found: SlotWindow?
        for item in items {
            guard case .slotWindow(let window) = item, window.beginAt < end, window.endAt > begin else { continue }
            if let earlier = found, earlier.beginAt <= window.beginAt { continue }
            found = window
        }
        return found
    }

    /// The evaluation with `id` among agenda items, if it is there.
    nonisolated static func evaluation(id: Int64, in items: [AgendaItem]) -> Evaluation? {
        for item in items {
            if case .evaluation(let evaluation) = item, evaluation.id == id {
                return evaluation
            }
        }
        return nil
    }
}
