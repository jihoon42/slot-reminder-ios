import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// Writes personal events (docs/app-ios.md §6). Events live in the agenda and nowhere else, so nothing is kept
/// here: a write goes to the server and, when it has answered, the agenda is read again behind the screen — the
/// editor does not wait for it. A 404 on a change means the event is gone: the agenda is read again so that the
/// grid drops it. 401s never reach this class: the middleware signs the session out and the call is abandoned.
@MainActor
@Observable
final class EventStore {
    /// The agenda reload the last write started. The screens do not wait for it; tests do.
    @ObservationIgnored private(set) var agendaReload: Task<Void, Never>?

    @ObservationIgnored private let client: Client
    @ObservationIgnored private let agenda: AgendaStore
    /// Bumped by `reset()`; a write that outlives it changes nothing.
    @ObservationIgnored private var generation = 0

    /// - Parameter agenda: the store whose weeks show the events; it reloads after a write.
    init(client: Client, agenda: AgendaStore) {
        self.client = client
        self.agenda = agenda
    }

    /// `createEvent`: the whole event, answered with what the server stored.
    func create(_ input: PersonalEventInput, user: User) async -> Result<PersonalEvent, APIFailure> {
        await write(user: user) {
            switch try await self.client.createEvent(.init(body: .json(.init(input)))) {
            case .created(let created):
                return .success(PersonalEvent(try created.body.json))
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        }
    }

    /// `updateEvent`: the whole event again — the server replaces every field.
    func update(id: Int64, _ input: PersonalEventInput, user: User) async -> Result<PersonalEvent, APIFailure> {
        await write(user: user) {
            let path = Operations.updateEvent.Input.Path(eventId: id)
            switch try await self.client.updateEvent(.init(path: path, body: .json(.init(input)))) {
            case .ok(let ok):
                return .success(PersonalEvent(try ok.body.json))
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .notFound:
                return .failure(.notFound)
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        }
    }

    /// `deleteEvent`. nil when the event is gone — also when the server no longer had it, which is what was asked
    /// for.
    func delete(id: Int64, user: User) async -> APIFailure? {
        let result = await write(user: user) {
            switch try await self.client.deleteEvent(.init(path: .init(eventId: id))) {
            case .noContent:
                return .success(id)
            case .notFound:
                return .failure(.notFound)
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        }
        switch result {
        case .success, .failure(.notFound): return nil
        case .failure(let failure): return failure
        }
    }

    /// The session's user changed (docs/app-ios.md §5.1): a logout or another account drops what a running write
    /// would do. There is no list to forget.
    func sessionUserChanged(from previous: User?, to current: User?) {
        if let previous, previous.id != current?.id {
            reset()
        }
    }

    /// Signed out: a write still running changes nothing when it comes back.
    func reset() {
        generation += 1
    }

    /// Runs a write; the agenda is read again when the server stored the change, and when it answered that the
    /// event is gone. A write that outlives a logout changes nothing. (`Value: Sendable`: the result crosses from
    /// the call's context back to the main actor, which Swift 6.1 — CI's — checks.)
    private func write<Value: Sendable>(
        user: User, _ call: () async throws -> Result<Value, APIFailure>
    ) async -> Result<Value, APIFailure> {
        let generation = generation
        let result: Result<Value, APIFailure>
        do {
            result = try await call()
        } catch {
            result = .failure(APIFailure(thrown: error))
        }
        guard self.generation == generation else { return .failure(.sessionExpired) }
        switch result {
        case .success, .failure(.notFound):
            agendaReload = Task { [agenda] in
                await agenda.reloadAfterScheduleChange(user: user)
            }
        case .failure:
            break
        }
        return result
    }
}
