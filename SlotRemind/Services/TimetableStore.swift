import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// The timetable sets and their classes as the Timetable tab shows and edits them (docs/app-ios.md §6).
///
/// Nothing is kept on disk: the list is read from the server when the tab is entered and when it is pulled down.
/// A write answers as soon as the server has, with what the server stored, and the list changes with it. Classes
/// are in every week of their set's period, so a write that changes any also has the agenda read again, behind the
/// screen — the editor does not wait for it. A 404 means the list was out of date: it is read again.
/// 401s never reach this class: the middleware signs the session out and the call is simply abandoned.
@MainActor
@Observable
final class TimetableStore {
    /// Where the list stands against the server.
    enum LoadState: Equatable, Sendable {
        /// Nothing has been asked for yet.
        case idle
        case loading
        case loaded
        /// The last `listTimetables` failed; `sets` is what was loaded before, if anything was.
        case failed(APIFailure)
    }

    /// In the server's order: by first day, then by id.
    private(set) var sets: [Timetable] = []
    private(set) var loadState: LoadState = .idle

    /// The agenda reload the last write started. The screens do not wait for it; tests do.
    @ObservationIgnored private(set) var agendaReload: Task<Void, Never>?

    @ObservationIgnored private let client: Client
    @ObservationIgnored private let agenda: AgendaStore
    /// Bumped by `reset()`; a call that outlives it drops its result.
    @ObservationIgnored private var generation = 0

    /// - Parameter agenda: the store whose weeks show the classes; it reloads after a write.
    init(client: Client, agenda: AgendaStore) {
        self.client = client
        self.agenda = agenda
    }

    func set(id: Int64) -> Timetable? {
        sets.first { $0.id == id }
    }

    // MARK: - Loading

    /// `listTimetables`: every set with its classes. A failure keeps what was loaded before.
    func load() async {
        let generation = generation
        loadState = .loading
        let outcome: Result<[Timetable], APIFailure>
        do {
            switch try await client.listTimetables(.init()) {
            case .ok(let ok):
                outcome = .success(try ok.body.json.map(Timetable.init))
            case .unauthorized:
                outcome = .failure(.unauthorized)  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                outcome = .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            outcome = .failure(APIFailure(thrown: error))
        }
        guard self.generation == generation else { return }
        switch outcome {
        case .success(let sets):
            self.sets = sets
            loadState = .loaded
        case .failure(.sessionExpired):
            loadState = .idle  // signed out: `reset()` is on its way
        case .failure(let failure):
            loadState = .failed(failure)
        }
    }

    /// The session's user changed (docs/app-ios.md §5.1): a logout or another account forgets the list. Nothing is
    /// loaded here — the tab reads the list when it is entered.
    func sessionUserChanged(from previous: User?, to current: User?) {
        if let previous, previous.id != current?.id {
            reset()
        }
    }

    /// Signed out: forget the list. A call still running drops its result.
    func reset() {
        generation += 1
        sets = []
        loadState = .idle
    }

    // MARK: - Sets

    /// `createTimetable`. A new set has no classes, so no week changes and the agenda is left alone.
    func createSet(_ input: TimetableInput) async -> Result<Timetable, APIFailure> {
        await write(reloadingAgendaFor: nil) {
            switch try await self.client.createTimetable(.init(body: .json(.init(input)))) {
            case .created(let created):
                return .success(try Timetable(try created.body.json))
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } apply: { set in
            self.upsert(set)
        }
    }

    /// `updateTimetable`: the name and the period, all three every time (the server replaces them all).
    func updateSet(id: Int64, _ input: TimetableInput, user: User) async -> Result<Timetable, APIFailure> {
        await write(reloadingAgendaFor: user) {
            let path = Operations.updateTimetable.Input.Path(timetableId: id)
            switch try await self.client.updateTimetable(.init(path: path, body: .json(.init(input)))) {
            case .ok(let ok):
                return .success(try Timetable(try ok.body.json))
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .notFound:
                return .failure(.notFound)
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } apply: { set in
            self.upsert(set)
        }
    }

    /// `deleteTimetable`: the set and its classes. nil when it is gone — also when the server no longer had it,
    /// which is what was asked for; the list is read again then.
    func deleteSet(id: Int64, user: User) async -> APIFailure? {
        let result = await write(reloadingAgendaFor: user) {
            switch try await self.client.deleteTimetable(.init(path: .init(timetableId: id))) {
            case .noContent:
                return .success(id)
            case .notFound:
                return .failure(.notFound)
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } apply: { id in
            self.sets.removeAll { $0.id == id }
        }
        return Self.deletionFailure(result)
    }

    // MARK: - Classes

    /// `createTimetableItem` when `id` is nil, `replaceTimetableItem` otherwise: the whole class with all its
    /// cells either way. `.overlap` names the cell the server could not place.
    func saveItem(
        _ input: TimetableItemInput, id: Int64?, in timetableID: Int64, user: User
    ) async -> Result<TimetableItem, APIFailure> {
        await write(reloadingAgendaFor: user) {
            if let id {
                return try await self.replaceItem(input, id: id, in: timetableID)
            }
            return try await self.createItem(input, in: timetableID)
        } apply: { item in
            self.upsert(item, replacing: id)
        }
    }

    /// `deleteTimetableItem`. nil when the class is gone, as for `deleteSet`.
    func deleteItem(id: Int64, in timetableID: Int64, user: User) async -> APIFailure? {
        let result = await write(reloadingAgendaFor: user) {
            let path = Operations.deleteTimetableItem.Input.Path(timetableId: timetableID, itemId: id)
            switch try await self.client.deleteTimetableItem(.init(path: path)) {
            case .noContent:
                return .success(id)
            case .notFound:
                return .failure(.notFound)
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } apply: { id in
            self.updateItems(of: timetableID) { items in
                items.removeAll { $0.id == id }
            }
        }
        return Self.deletionFailure(result)
    }

    private func createItem(
        _ input: TimetableItemInput, in timetableID: Int64
    ) async throws -> Result<TimetableItem, APIFailure> {
        let path = Operations.createTimetableItem.Input.Path(timetableId: timetableID)
        switch try await client.createTimetableItem(.init(path: path, body: .json(.init(input)))) {
        case .created(let created):
            return .success(TimetableItem(try created.body.json))
        case .badRequest(let badRequest):
            return .failure(APIFailure(try badRequest.body.json))
        case .conflict(let conflict):
            return .failure(APIFailure(try conflict.body.json))
        case .notFound:
            return .failure(.notFound)
        case .unauthorized:
            return .failure(.unauthorized)
        case .undocumented(let status, _):
            return .failure(APIFailure.unexpected(status: status))
        }
    }

    private func replaceItem(
        _ input: TimetableItemInput, id: Int64, in timetableID: Int64
    ) async throws -> Result<TimetableItem, APIFailure> {
        let path = Operations.replaceTimetableItem.Input.Path(timetableId: timetableID, itemId: id)
        switch try await client.replaceTimetableItem(.init(path: path, body: .json(.init(input)))) {
        case .ok(let ok):
            return .success(TimetableItem(try ok.body.json))
        case .badRequest(let badRequest):
            return .failure(APIFailure(try badRequest.body.json))
        case .conflict(let conflict):
            return .failure(APIFailure(try conflict.body.json))
        case .notFound:
            return .failure(.notFound)
        case .unauthorized:
            return .failure(.unauthorized)
        case .undocumented(let status, _):
            return .failure(APIFailure.unexpected(status: status))
        }
    }

    // MARK: - One write

    /// Runs a write and applies what it came to: the list takes the server's answer, and the agenda is read again
    /// when `user` is given. A 404 means the list no longer matched the server, so both are read again. A write
    /// that outlives a logout changes nothing. (`Value: Sendable`: the result crosses from the call's context back
    /// to the main actor, which Swift 6.1 — CI's — checks.)
    private func write<Value: Sendable>(
        reloadingAgendaFor user: User?,
        _ call: () async throws -> Result<Value, APIFailure>,
        apply: (Value) -> Void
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
        case .success(let value):
            apply(value)
            reloadAgenda(for: user)
        case .failure(.notFound):
            await load()
            reloadAgenda(for: user)
        case .failure:
            break
        }
        return result
    }

    /// A deletion that found nothing to delete has nothing left to do either.
    private static func deletionFailure(_ result: Result<Int64, APIFailure>) -> APIFailure? {
        switch result {
        case .success, .failure(.notFound): nil
        case .failure(let failure): failure
        }
    }

    private func reloadAgenda(for user: User?) {
        guard let user else { return }
        agendaReload = Task { [agenda] in
            await agenda.reloadAfterScheduleChange(user: user)
        }
    }

    // MARK: - The list after a write

    private func upsert(_ set: Timetable) {
        sets.removeAll { $0.id == set.id }
        sets.append(set)
        sets.sort { ($0.validFrom, $0.id) < ($1.validFrom, $1.id) }
    }

    /// The class the server answered with takes the place of the one that was sent, if one was.
    private func upsert(_ item: TimetableItem, replacing replaced: Int64?) {
        updateItems(of: item.timetableID) { items in
            items.removeAll { $0.id == item.id || $0.id == replaced }
            items.append(item)
            items.sort { $0.id < $1.id }
        }
    }

    private func updateItems(of timetableID: Int64, _ change: (inout [TimetableItem]) -> Void) {
        guard let index = sets.firstIndex(where: { $0.id == timetableID }) else { return }
        var items = sets[index].items
        change(&items)
        sets[index] = sets[index].with(items: items)
    }
}
