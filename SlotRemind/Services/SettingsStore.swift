import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// The notification settings as the Settings tab shows and changes them (docs/app-ios.md §4, §6).
///
/// A change is applied to the screen at once and sent shortly after — changes made within half a second go in one
/// PUT, and every PUT carries the whole object, because the server replaces the row and reads a missing boolean as
/// false. The server's answer, the canonical form (leads descending, unique), becomes what is shown. A save that
/// fails puts the last saved values back and says what went wrong under the sections the change came from; with no
/// network the same, with its own line. 401s never reach this class: the middleware signs the session out.
@MainActor
@Observable
final class SettingsStore {
    enum LoadState: Equatable, Sendable {
        case idle
        case loading
        case loaded
        /// `getNotificationSettings` failed; `settings` is what was loaded before, if anything was.
        case failed(APIFailure)
    }

    /// The parts of the screen a change can come from; a failed save is reported under them.
    enum Section: Hashable, Sendable, CaseIterable {
        case evaluationLeads
        case slotLeads
        case kinds
        case dailyDigest
        case quietHours
    }

    /// A save that did not get through: what went wrong, and the sections whose changes it carried.
    struct SaveFailure: Equatable, Sendable {
        let failure: APIFailure
        let sections: Set<Section>
    }

    /// How long after the last change the save goes out.
    nonisolated static let saveDelay: Duration = .milliseconds(500)

    /// What the screen shows: the server's settings with the user's latest changes applied; nil until loaded.
    private(set) var settings: NotificationSettings?
    private(set) var loadState: LoadState = .idle
    /// A change is waiting to be sent or on its way.
    private(set) var isSaving = false
    private(set) var saveFailure: SaveFailure?

    @ObservationIgnored private let client: Client
    @ObservationIgnored private let saveDelay: Duration
    /// What the server last confirmed: where a failed save goes back to.
    @ObservationIgnored private var lastSaved: NotificationSettings?
    /// The sections changed since the last save was sent.
    @ObservationIgnored private var pendingSections: Set<Section> = []
    @ObservationIgnored private var scheduledSave: Task<Void, Never>?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    /// Bumped by `reset()`; a call that outlives it drops its result.
    @ObservationIgnored private var generation = 0

    /// - Parameter saveDelay: how long changes are collected before one PUT; tests shorten it.
    init(client: Client, saveDelay: Duration = SettingsStore.saveDelay) {
        self.client = client
        self.saveDelay = saveDelay
    }

    // MARK: - Loading

    /// `getNotificationSettings`. What the user changed but has not saved yet is not overwritten.
    func load() async {
        let generation = generation
        loadState = .loading
        let outcome: Result<NotificationSettings, APIFailure>
        do {
            switch try await client.getNotificationSettings(.init()) {
            case .ok(let ok):
                outcome = .success(NotificationSettings(try ok.body.json))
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
        case .success(let loaded):
            lastSaved = loaded
            if pendingSections.isEmpty {
                settings = loaded
            }
            loadState = .loaded
        case .failure(.sessionExpired):
            loadState = .idle  // signed out: `reset()` is on its way
        case .failure(let failure):
            loadState = .failed(failure)
        }
    }

    // MARK: - Changing

    /// One change from the screen: shown at once, saved after `saveDelay` together with whatever else changes in
    /// that time. Nothing happens before the settings are loaded.
    func update(_ section: Section, _ change: (inout NotificationSettings) -> Void) {
        guard var current = settings else { return }
        change(&current)
        settings = current.normalized
        pendingSections.insert(section)
        saveFailure = nil
        isSaving = true
        scheduledSave?.cancel()
        let generation = generation
        scheduledSave = Task { [weak self, saveDelay] in
            try? await Task.sleep(for: saveDelay)
            guard !Task.isCancelled, let self, self.generation == generation else { return }
            await self.save()
        }
    }

    /// Sends what is unsaved without waiting for the delay (the screen is left, the app goes to the background), and
    /// returns once nothing is on its way.
    func flush() async {
        scheduledSave?.cancel()
        scheduledSave = nil
        await save()
    }

    /// One PUT with the whole object, after any save still running. Saves never interleave.
    private func save() async {
        let previous = inFlight
        let task = Task { [weak self] in
            await previous?.value
            await self?.performSave()
        }
        inFlight = task
        await task.value
        if inFlight == task {
            inFlight = nil
        }
    }

    private func performSave() async {
        guard let sent = settings, !pendingSections.isEmpty else {
            isSaving = false
            return
        }
        let sections = pendingSections
        pendingSections = []
        let generation = generation
        let result = await put(sent)
        guard self.generation == generation else { return }
        switch result {
        case .success(let saved):
            lastSaved = saved
            // A change made while the save was out is kept and goes with the next one.
            if pendingSections.isEmpty {
                settings = saved
            }
            saveFailure = nil
        case .failure(.sessionExpired):
            break  // signed out: `reset()` is on its way
        case .failure(let failure):
            saveFailure = SaveFailure(failure: failure, sections: sections)
            if pendingSections.isEmpty, let lastSaved {
                settings = lastSaved
            }
        }
        isSaving = !pendingSections.isEmpty
    }

    private func put(_ settings: NotificationSettings) async -> Result<NotificationSettings, APIFailure> {
        do {
            switch try await client.updateNotificationSettings(.init(body: .json(settings.schema))) {
            case .ok(let ok):
                return .success(NotificationSettings(try ok.body.json))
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

    // MARK: - Session

    /// The session's user changed (docs/app-ios.md §5.1): a logout or another account forgets the settings. Nothing
    /// is loaded here — the tab reads them when it is entered.
    func sessionUserChanged(from previous: User?, to current: User?) {
        if let previous, previous.id != current?.id {
            reset()
        }
    }

    /// Signed out: forget everything. A call still running drops its result.
    func reset() {
        generation += 1
        scheduledSave?.cancel()
        scheduledSave = nil
        settings = nil
        lastSaved = nil
        pendingSections = []
        loadState = .idle
        isSaving = false
        saveFailure = nil
    }
}
