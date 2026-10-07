import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// Where a deep link leads (docs/app-ios.md §4, §12-1). A notification names an evaluation by id and nothing more —
/// a row of the history now, a push in step 6 — and there is no call for one evaluation, so it is looked for in the
/// agenda on hand first and then on the server, in the month after the notification was due (the evaluation it
/// announces is ahead of it, and 42 books at most a few weeks out). Cancelled evaluations are asked for too: the
/// notification of a cancellation should open the evaluation it is about, which the agenda no longer has. A slot
/// reminder names its window by its start; that window is opened from the agenda on hand only.
@MainActor
@Observable
final class Router {
    /// How far around the notification's time the server is asked, when the agenda does not have the evaluation.
    nonisolated static let lookBehind: TimeInterval = 24 * 3600
    nonisolated static let lookAhead: TimeInterval = 30 * 24 * 3600

    @ObservationIgnored private let client: Client
    @ObservationIgnored private let agenda: AgendaStore

    init(client: Client, agenda: AgendaStore) {
        self.client = client
        self.agenda = agenda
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

    /// The open slot window beginning at `begin` in the agenda on hand, if it is there — the window a slot reminder
    /// is about. Nothing is asked of the server: a window that is gone was booked or closed, and there is nothing
    /// to show for it.
    func slotWindow(begin: Date) -> SlotWindow? {
        Self.slotWindow(begin: begin, in: agenda.allItems)
    }

    /// The slot window beginning at `begin` among agenda items, if it is there.
    nonisolated static func slotWindow(begin: Date, in items: [AgendaItem]) -> SlotWindow? {
        for item in items {
            if case .slotWindow(let window) = item, window.beginAt == begin {
                return window
            }
        }
        return nil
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
