import APIClient
import Foundation
import Observation
import OpenAPIRuntime
import os

/// The agenda as the screens see it (docs/app-ios.md §6): weeks keyed by their Monday 00:00 in the display zone,
/// loaded in one `getAgenda` call for last week, this week and the two after, shown from the disk cache first.
///
/// Every refresh (launch, foreground, pull) asks the server for a 42 sync before reading the agenda (§5.2):
/// `requestSync`, and when the server says it moved the sync forward, `getSyncStatus` every two seconds until its
/// `last_success_at` has passed the one the request answered with — the worker has been through — or twenty
/// seconds are up; then `getAgenda`. Demo accounts have no sync. A sync requested less than a minute ago is not
/// repeated — the server would ignore it — and `getSyncStatus` is read instead, so a paused sync is still noticed.
/// Moving to another week in the grid only reads that week's agenda, and so does a push about the agenda; signing
/// in to 42 again reads the status and the agenda, and a change of the server's zone, of a timetable or of an
/// event reads the agenda again without the cache. 401s never reach this class: the middleware signs the session
/// out and the call is simply abandoned.
///
/// The home-screen widget follows the agenda on hand (docs/app-ios.md §4 "위젯"): after every read, from the
/// cache or the server, its snapshot is written to the app group, and `reset()` removes it.
@MainActor
@Observable
final class AgendaStore {
    enum Trigger: Equatable, Sendable {
        /// The session was just restored or created.
        case launch
        /// `scenePhase == .active`.
        case foreground
        /// The user pulled a list down; the sync is always requested.
        case pullToRefresh
        /// The user moved to another week in the grid: the agenda is read and the sync is left alone.
        case navigation
        /// The user signed in to 42 again from the paused-sync banner: the sync status and the agenda are read.
        /// No sync is requested — the server put it back on its schedule itself when it took the login.
        case relogin
        /// The server now schedules in another zone (`updateMe`): what was cached before is thrown away and the
        /// agenda is read again; the sync is left alone.
        case serverZoneChanged
        /// A timetable set, one of its classes or a personal event was written: the weeks it touches have other
        /// items now, and the 42 items other conflicts. As after a change of zone, the cache goes and the agenda
        /// is read again.
        case scheduleChanged
        /// A notification about the agenda arrived while the app was in front (docs/app-ios.md §5.3): the agenda
        /// is read again and the sync is left alone — the server ran one to plan the notification.
        case push

        /// Whether what was cached before is no longer what the server would answer.
        var discardsCache: Bool {
            self == .serverZoneChanged || self == .scheduleChanged
        }
    }

    nonisolated static let weeksBefore = 1
    nonisolated static let weeksAfter = 2
    /// How long a `requestSync` keeps the next refresh from requesting again.
    nonisolated static let syncRequestInterval: TimeInterval = 60
    /// How often the status is read while a requested sync runs, and how many reads at most (20 s): the worker takes
    /// the request at its next tick (architecture.md §5.2: 3 s in production, 10 s by default) and a sync takes a
    /// few seconds more, so an agenda read on a fixed delay mostly came back with the data from before it.
    nonisolated static let syncPollInterval: Duration = .seconds(2)
    nonisolated static let syncPollAttempts = 10

    /// Loaded weeks by Monday 00:00 in `timeZone`. Items that cross a week boundary are in both weeks.
    private(set) var weeks: [Date: Agenda] = [:]
    private(set) var syncState: SyncState = .unknown
    /// Set while the device and the server count time differently (`mismatch(device:serverIdentifier:now:)`); nil
    /// when they agree or no user is loaded.
    private(set) var timeZoneMismatch: TimeZoneMismatch?
    /// What the last refresh did about the sync; nil before the first one.
    private(set) var lastRefresh: RefreshOutcome?
    private(set) var isLoading = false
    /// The zone `weeks` is keyed in: `TimeZone.current` as of the last refresh.
    private(set) var timeZone: TimeZone

    @ObservationIgnored private let client: Client
    @ObservationIgnored private let cache: AgendaCache
    @ObservationIgnored private let widget: WidgetSnapshotStore?
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let currentTimeZone: @Sendable () -> TimeZone
    @ObservationIgnored private let sleep: @Sendable (Duration) async -> Void
    @ObservationIgnored private var userID: Int64?
    @ObservationIgnored private var lastSyncRequestAt: Date?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    /// Bumped by `reset()`; a refresh that outlives it drops its results.
    @ObservationIgnored private var generation = 0

    private static let logger = Logger(subsystem: "com.slotremind.app", category: "agenda")

    /// - Parameters:
    ///   - widget: where the widget's snapshot goes; nil where there is no widget to feed (most tests).
    ///   - now: the clock; tests pin it.
    ///   - timeZone: the display zone, read at every refresh; `TimeZone.current` in the app.
    ///   - sleep: how to wait between the status reads of a requested sync; tests make it instant.
    init(
        client: Client,
        cache: AgendaCache,
        widget: WidgetSnapshotStore? = nil,
        now: @escaping @Sendable () -> Date = { Date() },
        timeZone: @escaping @Sendable () -> TimeZone = { .current },
        sleep: @escaping @Sendable (Duration) async -> Void = { try? await Task.sleep(for: $0) }
    ) {
        self.client = client
        self.cache = cache
        self.widget = widget
        self.now = now
        self.currentTimeZone = timeZone
        self.sleep = sleep
        self.timeZone = timeZone()
    }

    // MARK: - Reading

    /// Monday 00:00 of the week containing `now`, in the current display zone.
    var currentWeekStart: Date {
        TimeRules.weekStart(containing: now(), in: timeZone)
    }

    /// Whether the first load of this session is over: something is on hand (from the cache or the server), or
    /// the refresh ended empty-handed — the status line says why. What waits for the first agenda waits for this
    /// (docs/app-ios.md §5.3): a tapped notification, and the one offer to turn notifications on. The sync request
    /// answers before the agenda is read, so `lastRefresh` alone is too early; and the weeks of one load go into
    /// `weeks` together, so that what is on hand is never half of them.
    var isFirstLoadOver: Bool {
        !weeks.isEmpty || (!isLoading && lastRefresh != nil)
    }

    /// Every loaded item once, weeks in order and the server's order inside a week.
    var allItems: [AgendaItem] {
        var seen = Set<String>()
        return weeks.keys.sorted().flatMap { weeks[$0]?.items ?? [] }.filter { seen.insert($0.id).inserted }
    }

    /// The Mondays a refresh keeps warm around `now`: last week, this week and the two after (docs/app-ios.md §6).
    nonisolated static func defaultWeekStarts(now: Date, timeZone: TimeZone) -> [Date] {
        let current = TimeRules.weekStart(containing: now, in: timeZone)
        return (-weeksBefore...weeksAfter).map { TimeRules.weekStart(current, offsetBy: $0, in: timeZone) }
    }

    // MARK: - Loading

    /// The standard refresh: the four weeks around today.
    func refresh(user: User, trigger: Trigger) async {
        await load(
            weekStarts: Self.defaultWeekStarts(now: now(), timeZone: currentTimeZone()), user: user, trigger: trigger)
    }

    /// Any Mondays (the week the user moved to in the grid, with `.navigation`), cache first, then one `getAgenda`
    /// per run of consecutive weeks. Refreshes run one after another, never interleaved. A load that queued up
    /// behind another keeps the `generation` it was called with: when a `reset()` has passed by the time its turn
    /// comes, the person it was for is gone and it does nothing.
    func load(weekStarts: [Date], user: User, trigger: Trigger) async {
        let generation = generation
        let previous = inFlight
        let task = Task { [weak self] in
            await previous?.value
            await self?.perform(weekStarts: weekStarts.sorted(), user: user, trigger: trigger, generation: generation)
        }
        inFlight = task
        await task.value
        if inFlight == task {
            inFlight = nil
        }
    }

    /// The server now expands this user's timetable in another zone (`updateMe`, docs/app-ios.md §2): every week on
    /// hand is read again from the server, and nothing cached before the change is kept — its class occurrences
    /// are at the old zone's times. When the server cannot be reached the weeks stay as they are and the state is
    /// offline.
    func reloadAfterServerZoneChange(user: User) async {
        await reloadDiscardingCache(user: user, trigger: .serverZoneChanged)
    }

    /// A timetable set, a class or a personal event was created, changed or deleted (docs/app-ios.md §6): classes
    /// come and go in every week of their set's period, an event in the weeks it touches, and the server's
    /// conflicts with them. The same reload as after a change of zone — nothing cached is kept, every week on hand
    /// is read again — and no 42 sync is asked for: nothing changed on 42.
    func reloadAfterScheduleChange(user: User) async {
        await reloadDiscardingCache(user: user, trigger: .scheduleChanged)
    }

    /// Every week on hand and the four around today, from the server.
    private func reloadDiscardingCache(user: User, trigger: Trigger) async {
        let weekStarts = Set(weeks.keys).union(Self.defaultWeekStarts(now: now(), timeZone: currentTimeZone()))
        await load(weekStarts: Array(weekStarts), user: user, trigger: trigger)
    }

    /// The session's user changed (docs/app-ios.md §5.1): a login loads the agenda, a logout forgets it, and
    /// another account taking over without a logout in between (signing in to 42 again as someone else) is both —
    /// the first user's weeks and files go before the second user's are read. The same user with a refreshed
    /// profile changes nothing.
    func sessionUserChanged(from previous: User?, to current: User?) async {
        switch (previous, current) {
        case (nil, let user?):
            await refresh(user: user, trigger: .launch)
        case (.some, nil):
            await reset()
        case (let departing?, let user?) where departing.id != user.id:
            await reset()
            await refresh(user: user, trigger: .launch)
        case (nil, nil), (.some, .some):
            break
        }
    }

    /// Signed out: forget the memory and the user's files. A refresh still running drops its results.
    func reset() async {
        generation += 1
        let departing = userID
        weeks = [:]
        syncState = .unknown
        timeZoneMismatch = nil
        lastRefresh = nil
        isLoading = false
        userID = nil
        lastSyncRequestAt = nil
        if let departing {
            try? await cache.removeAll(userID: departing)
        }
        try? await widget?.clear()
    }

    // MARK: - One refresh

    private func perform(weekStarts: [Date], user: User, trigger: Trigger, generation: Int) async {
        guard self.generation == generation else { return }
        let zone = currentTimeZone()
        if zone != timeZone || userID != user.id {
            // The keys changed meaning (or the person did): start over.
            weeks = [:]
            syncState = .unknown
            if userID != user.id {
                lastSyncRequestAt = nil
            }
            timeZone = zone
            userID = user.id
        }
        timeZoneMismatch = Self.mismatch(device: zone, serverIdentifier: user.timeZoneIdentifier, now: now())
        isLoading = true
        defer {
            if self.generation == generation {
                isLoading = false
            }
        }

        if trigger.discardsCache {
            try? await cache.removeAll(userID: user.id)
            guard self.generation == generation else { return }
        }
        // The cached weeks go in together once they are all read: nothing sees half of them (`isFirstLoadOver`).
        var restored: [Date: Components.Schemas.Agenda] = [:]
        for start in weekStarts where weeks[start] == nil {
            guard let cached = await cache.load(userID: user.id, weekStart: start, timeZone: zone) else { continue }
            guard self.generation == generation else { return }
            restored[start] = cached
        }
        for start in restored.keys.sorted() {
            guard let cached = restored[start] else { continue }
            weeks[start] = Agenda(cached)
            if syncState == .unknown {
                syncState = .synced(lastSyncAt: cached.last_sync_at)
            }
        }
        if !restored.isEmpty {
            await publishWidgetSnapshot()
            guard self.generation == generation else { return }
        }

        if user.isDemo {
            lastRefresh = .notRequested
        } else {
            switch trigger {
            case .launch, .foreground, .pullToRefresh:
                guard await requestSync(trigger: trigger, generation: generation) else { return }
            case .relogin:
                lastRefresh = .notRequested
                guard await readSyncStatus(generation: generation) else { return }
            case .navigation, .serverZoneChanged, .scheduleChanged, .push:
                break
            }
        }

        for run in Self.consecutiveRuns(weekStarts, in: zone) {
            guard await fetch(run: run, user: user, zone: zone, generation: generation) else { return }
        }
    }

    /// `requestSync`, or `getSyncStatus` when one was requested less than a minute ago. Returns false when the
    /// session expired and nothing more should be done.
    private func requestSync(trigger: Trigger, generation: Int) async -> Bool {
        let recentlyRequested =
            lastSyncRequestAt.map { now().timeIntervalSince($0) < Self.syncRequestInterval } ?? false
        if trigger != .pullToRefresh, recentlyRequested {
            lastRefresh = .notRequested
            return await readSyncStatus(generation: generation)
        }

        do {
            switch try await client.requestSync(.init()) {
            case .accepted(let accepted):
                let status = SyncStatus(try accepted.body.json)
                guard self.generation == generation else { return false }
                lastSyncRequestAt = now()
                lastRefresh = .requested(status.requested)
                apply(status)
                Self.logger.notice(
                    "sync requested=\(status.requested, privacy: .public) trigger=\(String(describing: trigger), privacy: .public)"
                )
                if status.requested {
                    guard await waitForSync(after: status.lastSuccessAt, generation: generation) else { return false }
                }
            case .conflict(let conflict):
                let failure = APIFailure(try conflict.body.json)
                guard self.generation == generation else { return false }
                lastRefresh = .failed(failure)
                syncState = .paused(lastSyncAt: syncState.lastSyncAt)
                Self.logger.notice("sync paused (409)")
            case .unauthorized:
                guard self.generation == generation else { return false }
                lastRefresh = .failed(.unauthorized)
            case .undocumented(let status, _):
                guard self.generation == generation else { return false }
                lastRefresh = .failed(APIFailure.unexpected(status: status))
            }
        } catch {
            let failure = APIFailure(thrown: error)
            if failure == .sessionExpired { return false }
            guard self.generation == generation else { return false }
            lastRefresh = .failed(failure)
            Self.logger.notice("sync request failed: \(String(describing: failure), privacy: .public)")
        }
        return self.generation == generation
    }

    /// `getSyncStatus`: whether the sync is paused. Returns false when the session expired and nothing more should
    /// be done.
    private func readSyncStatus(generation: Int) async -> Bool {
        if case .abandoned = await readStatus(generation: generation) { return false }
        return true
    }

    /// A requested sync is running: `getSyncStatus` every `syncPollInterval` until its `last_success_at` is past
    /// `previous` — the one the request answered with, from before the worker took it — or `syncPollAttempts`
    /// reads have gone by; the agenda is read after either. A paused status ends the wait at once (the banner says
    /// so), and so does a status that cannot be read: the agenda call then says what the server is up to. Returns
    /// false when the session expired and nothing more should be done.
    private func waitForSync(after previous: Date?, generation: Int) async -> Bool {
        for attempt in 1...Self.syncPollAttempts {
            await sleep(Self.syncPollInterval)
            guard self.generation == generation else { return false }
            switch await readStatus(generation: generation) {
            case .status(let status):
                if status.pausedReason != nil {
                    Self.logger.notice("sync paused while waiting (read \(attempt, privacy: .public))")
                    return true
                }
                if let latest = status.lastSuccessAt, previous.map({ latest > $0 }) ?? true {
                    Self.logger.notice("sync finished (read \(attempt, privacy: .public))")
                    return true
                }
            case .unavailable:
                return true
            case .abandoned:
                return false
            }
        }
        Self.logger.notice("sync still running after \(Self.syncPollAttempts, privacy: .public) status reads")
        return true
    }

    private enum StatusRead {
        case status(SyncStatus)
        /// The demo 404, a transport failure, anything else: the agenda call decides the state.
        case unavailable
        /// The session expired, or the store was reset meanwhile: nothing more should be done.
        case abandoned
    }

    /// One `getSyncStatus`, applied to the state when it answers.
    private func readStatus(generation: Int) async -> StatusRead {
        do {
            switch try await client.getSyncStatus(.init()) {
            case .ok(let ok):
                let status = SyncStatus(try ok.body.json)
                guard self.generation == generation else { return .abandoned }
                apply(status)
                return .status(status)
            case .unauthorized, .undocumented:
                return self.generation == generation ? .unavailable : .abandoned
            }
        } catch {
            if APIFailure(thrown: error) == .sessionExpired { return .abandoned }
            return self.generation == generation ? .unavailable : .abandoned
        }
    }

    /// A status from either sync call: paused when it says so, otherwise no longer paused.
    private func apply(_ status: SyncStatus) {
        if status.pausedReason != nil {
            syncState = .paused(lastSyncAt: status.lastSuccessAt ?? syncState.lastSyncAt)
        } else if case .paused = syncState {
            syncState = .synced(lastSyncAt: status.lastSuccessAt ?? syncState.lastSyncAt)
        }
    }

    /// One `getAgenda` for consecutive weeks, split into the weeks and cached. Returns false when the session expired.
    private func fetch(run: [Date], user: User, zone: TimeZone, generation: Int) async -> Bool {
        guard let first = run.first, let last = run.last else { return true }
        let from = first
        let to = TimeRules.weekRange(start: last, in: zone).upperBound
        do {
            switch try await client.getAgenda(.init(query: .init(from: from, to: to))) {
            case .ok(let ok):
                let schema = try ok.body.json
                guard self.generation == generation else { return false }
                // All the weeks of the answer at once, then the cache: nothing sees half of them.
                let slices = run.map { ($0, Self.slice(schema, to: TimeRules.weekRange(start: $0, in: zone))) }
                for (start, slice) in slices {
                    weeks[start] = Agenda(slice)
                }
                await publishWidgetSnapshot()
                guard self.generation == generation else { return false }
                for (start, slice) in slices {
                    try? await cache.save(slice, userID: user.id, weekStart: start, timeZone: zone)
                    guard self.generation == generation else { return false }
                }
                await cache.prune(userID: user.id, around: currentWeekStart, timeZone: zone)
                guard self.generation == generation else { return false }
                if case .paused = syncState {
                    syncState = .paused(lastSyncAt: schema.last_sync_at)
                } else {
                    syncState = .synced(lastSyncAt: schema.last_sync_at)
                }
                Self.logger.notice(
                    "agenda loaded weeks=\(run.count, privacy: .public) items=\(schema.items.count, privacy: .public)"
                )
            case .badRequest:
                // Our own range was wrong: a programming error, not a state the user can act on.
                Self.logger.error("agenda rejected the range (400)")
            case .unauthorized:
                break  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                guard self.generation == generation else { return false }
                markOffline(APIFailure.unexpected(status: status))
            }
        } catch {
            let failure = APIFailure(thrown: error)
            if failure == .sessionExpired { return false }
            guard self.generation == generation else { return false }
            markOffline(failure)
        }
        return true
    }

    /// The agenda could not be loaded: keep what is shown and say so, unless the sync is paused (more actionable).
    private func markOffline(_ failure: APIFailure) {
        if case .paused = syncState { return }
        syncState = .offline(lastSyncAt: syncState.lastSyncAt)
        Self.logger.notice("agenda offline: \(String(describing: failure), privacy: .public)")
    }

    // MARK: - The widget

    /// The widget's snapshot of the agenda on hand (docs/app-ios.md §4 "위젯"): written after every read, from the
    /// cache or the server; the store asks WidgetKit for the timelines again when it changed what the widget draws.
    /// A write that fails is nothing to the app — the widget keeps what it had.
    private func publishWidgetSnapshot() async {
        guard let widget else { return }
        try? await widget.write(WidgetSnapshot(items: allItems, now: now()))
    }

    // MARK: - Pure helpers

    /// Whether the device and the server count time differently right now (docs/app-ios.md §2): another zone, and
    /// another offset from UTC at `now`. Seoul and Tokyo never differ; Phoenix and Denver do only while Denver is on
    /// summer time. A server zone this device does not know is left alone.
    nonisolated static func mismatch(device: TimeZone, serverIdentifier: String, now: Date) -> TimeZoneMismatch? {
        guard
            let server = TimeZone(identifier: serverIdentifier), server.identifier != device.identifier,
            server.secondsFromGMT(for: now) != device.secondsFromGMT(for: now)
        else {
            return nil
        }
        return TimeZoneMismatch(device: device, server: server)
    }

    /// Sorted Mondays grouped into runs where each week starts where the previous one ends.
    nonisolated static func consecutiveRuns(_ weekStarts: [Date], in timeZone: TimeZone) -> [[Date]] {
        var runs: [[Date]] = []
        for start in weekStarts.sorted() {
            if let last = runs.last?.last, TimeRules.weekRange(start: last, in: timeZone).upperBound == start {
                runs[runs.count - 1].append(start)
            } else if runs.last?.last != start {
                runs.append([start])
            }
        }
        return runs
    }

    /// The part of a response that touches `range`, with `from`/`to` set to the range (what the cache checks).
    nonisolated static func slice(
        _ agenda: Components.Schemas.Agenda, to range: Range<Date>
    ) -> Components.Schemas.Agenda {
        var slice = agenda
        slice.from = range.lowerBound
        slice.to = range.upperBound
        slice.items = agenda.items.filter { item in
            let (start, end) = bounds(of: item)
            return start < range.upperBound && end > range.lowerBound
        }
        return slice
    }

    nonisolated static func bounds(of item: Components.Schemas.AgendaItem) -> (start: Date, end: Date) {
        switch item {
        case ._class(let occurrence): (occurrence.starts_at, occurrence.ends_at)
        case .event(let event): (event.starts_at, event.ends_at)
        case .evaluation(let evaluation): (evaluation.begin_at, evaluation.end_at)
        case .slot_window(let window): (window.begin_at, window.end_at)
        }
    }
}
