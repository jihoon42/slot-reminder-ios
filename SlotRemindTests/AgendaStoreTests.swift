import APIClient
import Foundation
import OpenAPIRuntime
import Testing
import os

@testable import SlotRemind

/// The refresh flow of docs/app-ios.md §5.2 and §6 against a scripted server and a temporary cache folder. A sync the
/// server moves forward (`sync-requested`) is waited for with status reads; one it ran a moment ago
/// (`sync-not-requested`) is not, so most tests use that one.
/// "Now" is Wednesday 2026-10-07 12:00 KST; the four weeks around it start on 09-28, 10-05, 10-12 and 10-19.
@MainActor
@Suite("AgendaStore")
struct AgendaStoreTests {
    /// 2026-10-07T03:00:00Z.
    static let fixedNow = Date(timeIntervalSince1970: 1_791_342_000)
    /// The agenda fixture's `last_sync_at`, 2026-10-07T02:55:00Z.
    static let fixtureLastSync = Date(timeIntervalSince1970: 1_791_341_700)
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt
    /// Mondays 00:00 KST as instants: 09-28, 10-05, 10-12, 10-19 (and 10-26 as the end of the range).
    static let mondays = [1_790_521_200, 1_791_126_000, 1_791_730_800, 1_792_335_600].map {
        Date(timeIntervalSince1970: TimeInterval($0))
    }
    static let rangeEnd = Date(timeIntervalSince1970: 1_792_940_400)

    static let user = User(
        id: 123_456, login: "student", displayName: nil, imageURL: nil, campusID: 78, timeZoneIdentifier: "Asia/Seoul",
        locale: .ko, isDemo: false, createdAt: fixedNow
    )
    static let demo = User(
        id: -1, login: "demo", displayName: nil, imageURL: nil, campusID: nil, timeZoneIdentifier: "Asia/Seoul",
        locale: .en, isDemo: true, createdAt: fixedNow
    )

    @MainActor
    final class Harness {
        let store: AgendaStore
        let transport: FakeTransport
        let cache: AgendaCache
        /// The widget's snapshot, under `root` like the cache; `widgetReloads` counts what WidgetKit would be told.
        let widget: WidgetSnapshotStore
        let widgetReloads = OSAllocatedUnfairLock(initialState: 0)
        let root: URL
        let slept = OSAllocatedUnfairLock<[Duration]>(initialState: [])
        let unauthorizedCalls = OSAllocatedUnfairLock(initialState: 0)
        private let clock = OSAllocatedUnfairLock(initialState: AgendaStoreTests.fixedNow)
        private let ownsRoot: Bool

        init(responses: [FakeTransport.Scripted], root: URL? = nil, timeZone: TimeZone = AgendaStoreTests.seoul) throws
        {
            ownsRoot = root == nil
            self.root =
                root ?? FileManager.default.temporaryDirectory.appending(path: "AgendaStoreTests-\(UUID().uuidString)")
            cache = AgendaCache(root: self.root)
            let widgetReloads = widgetReloads
            widget = WidgetSnapshotStore(
                directory: self.root.appending(path: "widget", directoryHint: .isDirectory),
                reload: { widgetReloads.withLock { $0 += 1 } })
            transport = FakeTransport(responses)
            let slept = slept
            let unauthorizedCalls = unauthorizedCalls
            let clock = clock
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [
                    AuthMiddleware(
                        token: { "fixture-session-token" },
                        onUnauthorized: { _ in unauthorizedCalls.withLock { $0 += 1 } }
                    )
                ]
            )
            store = AgendaStore(
                client: client,
                cache: cache,
                widget: widget,
                now: { clock.withLock { $0 } },
                timeZone: { timeZone },
                sleep: { duration in slept.withLock { $0.append(duration) } }
            )
        }

        deinit {
            if ownsRoot {
                try? FileManager.default.removeItem(at: root)
            }
        }

        func advanceClock(by seconds: TimeInterval) {
            clock.withLock { $0 = $0.addingTimeInterval(seconds) }
        }

        /// Query items of the nth recorded request.
        func query(_ index: Int) async throws -> [String: String] {
            let recorded = await transport.recorded
            let path = try #require(recorded[index].path)
            let components = try #require(URLComponents(string: "https://api.example.com\(path)"))
            return Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        }

        func paths() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path?.split(separator: "?").first ?? "")" }
        }
    }

    // MARK: - Loading

    @Test("a refresh requests a sync, waits for it to finish, loads four weeks in one call and splits them")
    func refreshLoadsFourWeeks() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-requested"), .json(status: 200, fixture: "sync-completed"),
            .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .foreground)

        #expect(await harness.paths() == ["POST /me/sync", "GET /me/sync", "GET /me/agenda"])
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")
        let query = try await harness.query(2)
        #expect(query == ["from": "2026-09-27T15:00:00Z", "to": "2026-10-25T15:00:00Z"])

        #expect(harness.store.weeks.keys.sorted() == Self.mondays)
        #expect(
            harness.store.weeks.values.map(\.items.count).reduce(0, +) == 15, "the week-boundary event is in two weeks")
        #expect(harness.store.weeks[Self.mondays[0]]?.items.map(\.id) == ["evaluation:9004"])
        #expect(harness.store.weeks[Self.mondays[1]]?.items.count == 11)
        #expect(harness.store.weeks[Self.mondays[2]]?.items.map(\.id) == ["event:204", "slot_window:1792213200"])
        #expect(harness.store.weeks[Self.mondays[3]]?.items.map(\.id) == ["slot_window:1792630800"])
        #expect(harness.store.weeks[Self.mondays[1]]?.from == Self.mondays[1])
        #expect(harness.store.weeks[Self.mondays[1]]?.to == Self.mondays[2])
        #expect(harness.store.allItems.count == 14)

        #expect(harness.store.lastRefresh == .requested(true))
        #expect(harness.slept.withLock { $0 } == [.seconds(2)], "one status read, two seconds after the request")
        #expect(harness.store.syncState == .synced(lastSyncAt: Self.fixtureLastSync))
        #expect(harness.store.timeZoneMismatch == nil)
        #expect(!harness.store.isLoading)
        #expect(harness.store.timeZone == Self.seoul)
    }

    @Test("when the server ran a sync a moment ago there is nothing to wait for")
    func syncNotRequested() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .pullToRefresh)
        #expect(harness.store.lastRefresh == .requested(false))
        #expect(harness.slept.withLock { $0 }.isEmpty)
        #expect(harness.store.weeks.count == 4)
    }

    @Test("while a requested sync runs the status is read every two seconds, until last_success_at moves on")
    func waitsUntilTheSyncFinished() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-requested"), .json(status: 200, fixture: "sync-not-requested"),
            .json(status: 200, fixture: "sync-completed"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .pullToRefresh)
        #expect(await harness.paths() == ["POST /me/sync", "GET /me/sync", "GET /me/sync", "GET /me/agenda"])
        #expect(harness.slept.withLock { $0 } == [.seconds(2), .seconds(2)])
        #expect(harness.store.lastRefresh == .requested(true))
        #expect(harness.store.syncState == .synced(lastSyncAt: Self.fixtureLastSync), "the agenda's own time")
        #expect(harness.store.weeks.count == 4)
        #expect(!harness.store.isLoading)
    }

    @Test("a first sync, with no last_success_at before it, is finished by the first status that has one")
    func waitsForTheFirstSync() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-requested-first"), .json(status: 200, fixture: "sync-completed"),
            .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        #expect(await harness.paths() == ["POST /me/sync", "GET /me/sync", "GET /me/agenda"])
        #expect(harness.store.syncState == .synced(lastSyncAt: Self.fixtureLastSync))
    }

    @Test("after ten reads without a change the agenda is read anyway, and the status line keeps the server's time")
    func givesUpWaitingAfterTwentySeconds() async throws {
        let harness = try Harness(
            responses: [.json(status: 202, fixture: "sync-requested")]
                + Array(repeating: .json(status: 200, fixture: "sync-not-requested"), count: 10)
                + [.json(status: 200, fixture: "agenda")])
        await harness.store.refresh(user: Self.user, trigger: .pullToRefresh)
        let paths = await harness.paths()
        #expect(paths.count == 12)
        #expect(paths.last == "GET /me/agenda")
        #expect(paths.dropFirst().dropLast().allSatisfy { $0 == "GET /me/sync" })
        #expect(harness.slept.withLock { $0 } == Array(repeating: .seconds(2), count: 10))
        #expect(harness.store.lastRefresh == .requested(true))
        #expect(harness.store.syncState == .synced(lastSyncAt: Self.fixtureLastSync))
        #expect(harness.store.weeks.count == 4)
    }

    @Test("a status that says the sync is paused ends the wait at once: the banner, then the agenda")
    func pausedWhileWaiting() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-requested"), .json(status: 200, fixture: "sync-not-requested"),
            .json(status: 200, fixture: "sync-paused"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(await harness.paths() == ["POST /me/sync", "GET /me/sync", "GET /me/sync", "GET /me/agenda"])
        #expect(harness.slept.withLock { $0 }.count == 2, "no third read")
        #expect(harness.store.syncState == .paused(lastSyncAt: Self.fixtureLastSync))
        #expect(harness.store.lastRefresh == .requested(true))
        #expect(harness.store.weeks.count == 4)
    }

    @Test("a status that cannot be read ends the wait too: the agenda call says what the server is up to")
    func statusUnreachableWhileWaiting() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-requested"), .networkFailure, .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .pullToRefresh)
        #expect(await harness.paths() == ["POST /me/sync", "GET /me/sync", "GET /me/agenda"])
        #expect(harness.slept.withLock { $0 }.count == 1)
        #expect(harness.store.syncState == .synced(lastSyncAt: Self.fixtureLastSync))
        #expect(harness.store.weeks.count == 4)
    }

    @Test("a demo account loads the agenda without touching the sync")
    func demoSkipsSync() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "agenda-empty")])
        await harness.store.refresh(user: Self.demo, trigger: .launch)
        #expect(await harness.paths() == ["GET /me/agenda"])
        #expect(harness.store.lastRefresh == .notRequested)
        #expect(harness.store.syncState == .synced(lastSyncAt: nil))
        #expect(harness.store.weeks.count == 4)
        #expect(harness.store.allItems.isEmpty)
    }

    @Test("a second refresh within a minute reads the status instead of requesting again; a pull always requests")
    func syncRequestThrottle() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 202, fixture: "sync-requested"), .json(status: 200, fixture: "sync-completed"),
            .json(status: 200, fixture: "agenda"),
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        #expect(harness.store.lastRefresh == .requested(false))
        harness.advanceClock(by: 30)
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(harness.store.lastRefresh == .notRequested)
        await harness.store.refresh(user: Self.user, trigger: .pullToRefresh)
        #expect(harness.store.lastRefresh == .requested(true))
        harness.advanceClock(by: 61)
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(harness.store.lastRefresh == .requested(false))
        #expect(
            await harness.paths() == [
                "POST /me/sync", "GET /me/agenda", "GET /me/sync", "GET /me/agenda",
                "POST /me/sync", "GET /me/sync", "GET /me/agenda", "POST /me/sync", "GET /me/agenda",
            ]
        )
    }

    // MARK: - Paused, offline, cache

    @Test("a 409 from requestSync marks the sync paused; the agenda still loads")
    func pausedOn409() async throws {
        let harness = try Harness(responses: [
            .json(status: 409, fixture: "error-sync-paused"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(harness.store.lastRefresh == .failed(.syncPaused))
        #expect(harness.store.syncState == .paused(lastSyncAt: Self.fixtureLastSync))
        #expect(harness.store.weeks.count == 4)
        #expect(harness.slept.withLock { $0 }.isEmpty)
    }

    @Test("getSyncStatus reporting token_invalid pauses too, and a later successful request clears it")
    func pausedFromStatus() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "sync-paused"), .json(status: 200, fixture: "agenda"),
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(harness.store.syncState == .paused(lastSyncAt: Self.fixtureLastSync))
        await harness.store.refresh(user: Self.user, trigger: .pullToRefresh)
        #expect(harness.store.syncState == .synced(lastSyncAt: Self.fixtureLastSync))
    }

    @Test("a network failure keeps the loaded weeks and reports offline with the last sync time")
    func offlineKeepsCache() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .networkFailure, .networkFailure,
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.refresh(user: Self.user, trigger: .pullToRefresh)
        #expect(harness.store.weeks.count == 4)
        #expect(harness.store.allItems.count == 14)
        #expect(harness.store.syncState == .offline(lastSyncAt: Self.fixtureLastSync))
        #expect(harness.store.lastRefresh == .failed(.network))
        #expect(!harness.store.isLoading)
    }

    @Test(
        "a 503 is the server saying it cannot: the refresh says so, and the agenda it could not give is offline")
    func serviceUnavailable() async throws {
        let harness = try Harness(responses: [.status(503), .status(503)])
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(await harness.paths() == ["POST /me/sync", "GET /me/agenda"], "the agenda is still asked for")
        #expect(harness.store.lastRefresh == .failed(.serviceUnavailable))
        #expect(harness.store.syncState == .offline(lastSyncAt: nil))
        #expect(harness.store.weeks.isEmpty)
        #expect(!harness.store.isLoading)
    }

    @Test("a cold start shows the cached weeks even when the server is unreachable")
    func coldStartFromCache() async throws {
        let first = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await first.store.refresh(user: Self.user, trigger: .launch)

        let second = try Harness(responses: [.networkFailure, .networkFailure], root: first.root)
        await second.store.refresh(user: Self.user, trigger: .launch)
        #expect(second.store.weeks.keys.sorted() == Self.mondays)
        #expect(second.store.allItems.count == 14)
        #expect(second.store.syncState == .offline(lastSyncAt: Self.fixtureLastSync))
        // The widget's snapshot was written from the cache, before the server was asked; what was on disk drew the
        // same, so WidgetKit was left alone.
        #expect(second.widget.read()?.evaluations.map(\.id) == [9002])
        #expect(second.widgetReloads.withLock { $0 } == 0)

        let third = try Harness(responses: [], root: first.root)
        await third.store.refresh(user: Self.demo, trigger: .launch)
        #expect(third.store.weeks.isEmpty, "the cache is per user and the demo user has no files")
    }

    @Test("the agenda is cached per week and read back as the same instants")
    func cacheRoundTrip() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        let cached = try #require(
            await harness.cache.load(userID: Self.user.id, weekStart: Self.mondays[1], timeZone: Self.seoul))
        #expect(Agenda(cached) == harness.store.weeks[Self.mondays[1]])
    }

    // MARK: - The widget

    @Test("a refresh leaves the widget the snapshot of the agenda on hand and asks for its timelines once per change")
    func widgetSnapshotFollowsRefresh() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        #expect(harness.widget.read() == nil)
        await harness.store.refresh(user: Self.user, trigger: .launch)
        let snapshot = try #require(harness.widget.read())
        #expect(snapshot == WidgetSnapshot(items: harness.store.allItems, now: Self.fixedNow))
        #expect(snapshot.refreshedAt == Self.fixedNow)
        #expect(
            snapshot.evaluations.map(\.id) == [9002],
            "the scheduled evaluation ahead; not the one over, the cancelled one or the completed one")
        #expect(
            snapshot.slotWindows.map(\.beginAt) == [Date(timeIntervalSince1970: 1_791_340_200)],
            "the window under way, whole; not the one over or the ones beyond two days")
        #expect(harness.widgetReloads.withLock { $0 } == 1)

        // The same agenda two minutes later: the file says so, WidgetKit is left alone.
        harness.advanceClock(by: 120)
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(harness.widget.read()?.refreshedAt == Self.fixedNow.addingTimeInterval(120))
        #expect(harness.widget.read()?.evaluations == snapshot.evaluations)
        #expect(harness.widgetReloads.withLock { $0 } == 1)
    }

    // MARK: - Zones, session, reset

    @Test("a refresh notes when the server schedules in another zone than the device's")
    func timeZoneMismatch() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "agenda-empty")])
        let parisUser = User(
            id: -1, login: "demo", displayName: nil, imageURL: nil, campusID: nil, timeZoneIdentifier: "Europe/Paris",
            locale: .fr, isDemo: true, createdAt: Self.fixedNow
        )
        await harness.store.refresh(user: parisUser, trigger: .launch)
        #expect(harness.store.timeZoneMismatch == TimeZoneMismatch(device: Self.seoul, server: Self.paris))
    }

    @Test(
        "the zones differ when their names do and their clocks do at that moment",
        arguments: [
            ("Asia/Seoul", "Asia/Seoul", 10, false),
            ("Asia/Seoul", "Asia/Tokyo", 10, false),  // another name, the same clock all year
            ("Asia/Seoul", "Europe/Paris", 10, true),
            ("Asia/Seoul", "Europe/Paris", 1, true),
            ("America/Phoenix", "America/Denver", 7, true),  // Denver is on summer time, Phoenix never is
            ("America/Phoenix", "America/Denver", 1, false),
            ("Europe/Paris", "Europe/Berlin", 7, false),
            ("Asia/Seoul", "Not/AZone", 10, false),  // a zone this device does not know is left alone
        ]
    )
    func mismatchRule(device: String, server: String, month: Int, expected: Bool) throws {
        let deviceZone = try #require(TimeZone(identifier: device))
        let components = DateComponents(year: 2026, month: month, day: 15, hour: 12)
        let now = try #require(TimeRules.calendar(in: .gmt).date(from: components))
        let mismatch = AgendaStore.mismatch(device: deviceZone, serverIdentifier: server, now: now)
        #expect((mismatch != nil) == expected)
        if let mismatch {
            #expect(mismatch.device == deviceZone)
            #expect(mismatch.server.identifier == server)
        }
    }

    @Test("a 401 is left to the middleware: the store changes nothing")
    func sessionExpired() async throws {
        let harness = try Harness(responses: [.json(status: 401, fixture: "error-unauthorized")])
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(harness.unauthorizedCalls.withLock { $0 } == 1)
        #expect(await harness.paths() == ["POST /me/sync"])
        #expect(harness.store.lastRefresh == nil)
        #expect(harness.store.syncState == .unknown)
        #expect(harness.store.weeks.isEmpty)
        #expect(!harness.store.isLoading)
    }

    @Test("reset forgets the weeks and deletes the user's files")
    func reset() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        #expect(FileManager.default.fileExists(atPath: harness.cache.userFolder(Self.user.id).path()))
        #expect(harness.widget.read() != nil)
        await harness.store.reset()
        #expect(harness.store.weeks.isEmpty)
        #expect(harness.store.syncState == .unknown)
        #expect(harness.store.lastRefresh == nil)
        #expect(harness.store.timeZoneMismatch == nil)
        #expect(!FileManager.default.fileExists(atPath: harness.cache.userFolder(Self.user.id).path()))
        #expect(harness.widget.read() == nil, "the widget shows the signed-out state")
        #expect(harness.widgetReloads.withLock { $0 } == 2)
    }

    @Test("a load that queued up before a reset does nothing when its turn comes: not even the cache files return")
    func queuedLoadDroppedByReset() async throws {
        // Only the sync request is answered; the agenda call the queued load would make has nothing to pop.
        let gate = GatedTransport(FakeTransport([.json(status: 202, fixture: "sync-not-requested")]))
        let client = Client(
            serverURL: try #require(URL(string: "https://api.example.com/v1")),
            configuration: APIClientFactory.configuration, transport: gate,
            middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })])
        let root = FileManager.default.temporaryDirectory.appending(path: "AgendaStoreTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = AgendaCache(root: root)
        let now = Self.fixedNow
        let zone = Self.seoul
        let store = AgendaStore(client: client, cache: cache, now: { now }, timeZone: { zone }, sleep: { _ in })

        let first = Task { await store.refresh(user: Self.user, trigger: .launch) }
        let queued = Task { await store.load(weekStarts: [Self.rangeEnd], user: Self.user, trigger: .navigation) }
        try await Task.sleep(for: .milliseconds(50))
        await store.reset()
        await gate.open()
        await first.value
        await queued.value

        #expect(store.weeks.isEmpty, "nothing of the user who left is loaded")
        #expect(store.syncState == .unknown)
        #expect(store.lastRefresh == nil)
        #expect(!store.isLoading)
        #expect(!FileManager.default.fileExists(atPath: cache.userFolder(Self.user.id).path()))
        let recorded = await gate.recorded()
        #expect(recorded == ["POST /me/sync"], "the queued load asks for nothing")
    }

    @Test("another week can be loaded on its own (3b: swiping to it)")
    func loadExtraWeek() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.load(weekStarts: [Self.rangeEnd], user: Self.user, trigger: .foreground)
        #expect(harness.store.weeks.count == 5)
        let query = try await harness.query(3)
        #expect(query == ["from": "2026-10-25T15:00:00Z", "to": "2026-11-01T15:00:00Z"])
        #expect(harness.store.weeks[Self.rangeEnd]?.items.isEmpty == true)
    }

    @Test("moving to another week reads only that week's agenda and leaves the sync alone")
    func navigationSkipsSync() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        harness.advanceClock(by: 300)
        await harness.store.load(weekStarts: [Self.rangeEnd], user: Self.user, trigger: .navigation)

        #expect(await harness.paths() == ["POST /me/sync", "GET /me/agenda", "GET /me/agenda"])
        let query = try await harness.query(2)
        #expect(query == ["from": "2026-10-25T15:00:00Z", "to": "2026-11-01T15:00:00Z"])
        #expect(harness.store.weeks.count == 5)
        #expect(harness.store.weeks[Self.rangeEnd]?.items.isEmpty == true)
        #expect(harness.store.lastRefresh == .requested(false), "still what the last sync request did")
        #expect(harness.slept.withLock { $0 }.isEmpty, "nothing to wait for")
        #expect(!harness.store.isLoading)
    }

    @Test("the first load is over once a refresh has ended, with or without an agenda, and starts over on reset")
    func firstLoadOver() async throws {
        let harness = try Harness(responses: [.networkFailure, .networkFailure])
        #expect(!harness.store.isFirstLoadOver, "nothing has been asked for yet")
        await harness.store.refresh(user: Self.user, trigger: .launch)
        #expect(harness.store.isFirstLoadOver, "the attempt ended empty-handed: the status line says offline")
        #expect(harness.store.weeks.isEmpty && harness.store.lastRefresh == .failed(.network))
        await harness.store.reset()
        #expect(!harness.store.isFirstLoadOver, "signed out: the next user's first load is ahead")
    }

    @Test("a notification about the agenda in the foreground reads the four weeks again and leaves the sync alone")
    func pushReadsTheAgendaOnly() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.refresh(user: Self.user, trigger: .push)
        #expect(await harness.paths() == ["POST /me/sync", "GET /me/agenda", "GET /me/agenda"])
        #expect(harness.store.weeks.count == 4)
        #expect(harness.store.lastRefresh == .requested(false), "still what the last sync request did")
        #expect(!AgendaStore.Trigger.push.discardsCache)
    }

    @Test("a week that cannot be loaded while moving is reported as offline; the others stay")
    func navigationOffline() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .networkFailure,
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.load(weekStarts: [Self.rangeEnd], user: Self.user, trigger: .navigation)
        #expect(harness.store.weeks.count == 4)
        #expect(harness.store.weeks[Self.rangeEnd] == nil)
        #expect(harness.store.syncState == .offline(lastSyncAt: Self.fixtureLastSync))
    }

    // MARK: - Signing in again, the server's zone, another account

    @Test("after signing in to 42 again the status and the agenda are read, and no sync is requested")
    func reloginReadsTheStatus() async throws {
        let harness = try Harness(responses: [
            .json(status: 409, fixture: "error-sync-paused"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .foreground)
        #expect(harness.store.syncState == .paused(lastSyncAt: Self.fixtureLastSync))

        await harness.store.refresh(user: Self.user, trigger: .relogin)
        #expect(
            await harness.paths() == ["POST /me/sync", "GET /me/agenda", "GET /me/sync", "GET /me/agenda"],
            "the server put the sync back on its schedule when it took the login")
        #expect(harness.store.syncState == .synced(lastSyncAt: Self.fixtureLastSync))
        #expect(harness.store.lastRefresh == .notRequested)
        #expect(harness.slept.withLock { $0 }.isEmpty)
        #expect(harness.store.weeks.count == 4)
    }

    @Test("a sync that is still paused after signing in again stays on the banner")
    func reloginStillPaused() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "sync-paused"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .relogin)
        #expect(harness.store.syncState == .paused(lastSyncAt: Self.fixtureLastSync))
    }

    @Test("when the server's zone changes every week on hand is read again from the server, not from the cache")
    func reloadAfterZoneChange() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "agenda-empty"), .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.load(weekStarts: [Self.rangeEnd], user: Self.user, trigger: .navigation)
        #expect(harness.store.weeks.count == 5)
        #expect(harness.store.allItems.count == 14)

        await harness.store.reloadAfterServerZoneChange(user: Self.user)
        #expect(
            await harness.paths() == ["POST /me/sync", "GET /me/agenda", "GET /me/agenda", "GET /me/agenda"],
            "the agenda only: the sync is left alone")
        let query = try await harness.query(3)
        #expect(query == ["from": "2026-09-27T15:00:00Z", "to": "2026-11-01T15:00:00Z"], "the five loaded weeks")
        #expect(harness.store.weeks.count == 5)
        #expect(harness.store.allItems.isEmpty, "what the server answers now, not what was there")
        let cached = try #require(
            await harness.cache.load(userID: Self.user.id, weekStart: Self.mondays[1], timeZone: Self.seoul))
        #expect(cached.items.isEmpty, "the cache holds the new answer")
        #expect(harness.store.lastRefresh == .requested(false), "still what the last sync request did")
    }

    @Test("when that reload fails the weeks stay, the state is offline and nothing cached before the change is left")
    func reloadAfterZoneChangeOffline() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .networkFailure,
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.reloadAfterServerZoneChange(user: Self.user)
        #expect(harness.store.weeks.count == 4)
        #expect(harness.store.allItems.count == 14)
        #expect(harness.store.syncState == .offline(lastSyncAt: Self.fixtureLastSync))
        #expect(!FileManager.default.fileExists(atPath: harness.cache.userFolder(Self.user.id).path()))
        #expect(!harness.store.isLoading)
    }

    @Test("a timetable or event change reads every week on hand again from the server, without the cache or the sync")
    func reloadAfterScheduleChange() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 200, fixture: "agenda-empty"), .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.refresh(user: Self.user, trigger: .launch)
        await harness.store.load(weekStarts: [Self.rangeEnd], user: Self.user, trigger: .navigation)
        #expect(harness.store.allItems.count == 14)
        harness.advanceClock(by: 300)

        await harness.store.reloadAfterScheduleChange(user: Self.user)
        #expect(
            await harness.paths() == ["POST /me/sync", "GET /me/agenda", "GET /me/agenda", "GET /me/agenda"],
            "the agenda only: nothing changed on 42")
        let query = try await harness.query(3)
        #expect(query == ["from": "2026-09-27T15:00:00Z", "to": "2026-11-01T15:00:00Z"], "the five loaded weeks")
        #expect(harness.store.weeks.count == 5)
        #expect(harness.store.allItems.isEmpty, "the classes the server has now, not the ones cached")
        let cached = try #require(
            await harness.cache.load(userID: Self.user.id, weekStart: Self.mondays[1], timeZone: Self.seoul))
        #expect(cached.items.isEmpty, "the cache holds the new answer")
        #expect(harness.store.syncState == .synced(lastSyncAt: nil), "what the new answer says")
        #expect(
            AgendaStore.Trigger.scheduleChanged.discardsCache && AgendaStore.Trigger.serverZoneChanged.discardsCache)
        #expect(!AgendaStore.Trigger.navigation.discardsCache && !AgendaStore.Trigger.pullToRefresh.discardsCache)
    }

    @Test("another account taking the session over forgets the first user's weeks and files, then loads its own")
    func accountSwitch() async throws {
        let other = User(
            id: 654_321, login: "student2", displayName: nil, imageURL: nil, campusID: 78,
            timeZoneIdentifier: "Asia/Seoul", locale: .en, isDemo: false, createdAt: Self.fixedNow
        )
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda-empty"),
        ])
        await harness.store.sessionUserChanged(from: nil, to: Self.user)
        #expect(harness.store.allItems.count == 14)
        #expect(FileManager.default.fileExists(atPath: harness.cache.userFolder(Self.user.id).path()))

        await harness.store.sessionUserChanged(from: Self.user, to: other)
        #expect(
            !FileManager.default.fileExists(atPath: harness.cache.userFolder(Self.user.id).path()),
            "the switch goes through reset(): the first user's files are deleted")
        #expect(harness.store.weeks.count == 4)
        #expect(harness.store.allItems.isEmpty, "nothing of the first user's agenda is left on screen")
        #expect(FileManager.default.fileExists(atPath: harness.cache.userFolder(other.id).path()))
        #expect(
            await harness.paths() == ["POST /me/sync", "GET /me/agenda", "POST /me/sync", "GET /me/agenda"],
            "the second user's sync is asked for, whatever the first one's was a moment ago")
        #expect(harness.store.lastRefresh == .requested(false))
    }

    @Test("a login loads the agenda, the same user with a new profile changes nothing, a logout forgets it")
    func sessionUserChanges() async throws {
        let harness = try Harness(responses: [
            .json(status: 202, fixture: "sync-not-requested"), .json(status: 200, fixture: "agenda"),
        ])
        await harness.store.sessionUserChanged(from: nil, to: Self.user)
        #expect(harness.store.weeks.count == 4)

        let moved = User(
            id: Self.user.id, login: Self.user.login, displayName: "New Name", imageURL: nil, campusID: 78,
            timeZoneIdentifier: "Europe/Paris", locale: .fr, isDemo: false, createdAt: Self.fixedNow
        )
        await harness.store.sessionUserChanged(from: Self.user, to: moved)
        #expect(await harness.transport.recorded.count == 2, "no request: the weeks are still this user's")
        #expect(harness.store.weeks.count == 4)

        await harness.store.sessionUserChanged(from: moved, to: nil)
        #expect(harness.store.weeks.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: harness.cache.userFolder(Self.user.id).path()))

        await harness.store.sessionUserChanged(from: nil, to: nil)
        #expect(await harness.transport.recorded.count == 2)
    }

    @Test("consecutive weeks are grouped into runs")
    func consecutiveRuns() {
        let m = Self.mondays
        #expect(AgendaStore.consecutiveRuns([m[2], m[0], m[1], m[3]], in: Self.seoul) == [[m[0], m[1], m[2], m[3]]])
        #expect(AgendaStore.consecutiveRuns([m[0], m[2], m[3]], in: Self.seoul) == [[m[0]], [m[2], m[3]]])
        #expect(AgendaStore.consecutiveRuns([m[1], m[1]], in: Self.seoul) == [[m[1]]])
        #expect(AgendaStore.consecutiveRuns([], in: Self.seoul).isEmpty)
    }
}
