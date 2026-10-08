import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The sample week behind `-uiTesting`, the previews and several tests (docs/app-ios.md §9): it has to hold
/// everything the grid can draw, fit the first screen whenever the app is started, and always leave rows for the
/// Upcoming tab — the smoke test and the screenshots stand on that.
@MainActor
@Suite("SampleAgenda")
struct SampleAgendaTests {
    nonisolated static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    nonisolated static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt

    nonisolated static func at(_ day: Int, _ hour: Int, _ minute: Int = 0, in zone: TimeZone = seoul) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: zone).date(from: components) ?? .distantPast
    }

    /// Monday 2026-10-05 00:00 KST.
    nonisolated static let weekStart = at(5, 0)

    @Test(
        "the pattern hangs on the hour after the current one, between 8 and 19",
        arguments: [
            (3, 0, 8), (6, 59, 8), (7, 0, 8), (7, 59, 8), (8, 10, 9), (12, 30, 13), (15, 59, 16), (18, 59, 19),
            (19, 0, 19), (21, 59, 19), (23, 30, 19),
        ]
    )
    func originHour(hour: Int, minute: Int, expected: Int) {
        #expect(SampleAgenda.originHour(now: Self.at(6, hour, minute), timeZone: Self.seoul) == expected)
    }

    @Test("the full week has every kind, both conflicts, lanes, a short slot and a day with three all-day events")
    func fullWeek() throws {
        let items = SampleAgenda.items(weekStart: Self.weekStart, timeZone: Self.seoul)
        #expect(Set(items.map(\.kind)) == Set(AgendaItem.Kind.allCases))
        #expect(items.contains { $0.kind == .evaluation && $0.hasConflict })
        #expect(items.contains { $0.kind == .slotWindow && $0.hasConflict })
        #expect(items.contains { $0.kind == .evaluation && !$0.hasConflict })
        #expect(items.contains { $0.kind == .classOccurrence && $0.color == nil })
        #expect(items.contains { $0.kind == .event && !$0.isAllDay && $0.color == nil })
        #expect(Set(items.map(\.id)).count == items.count)

        let layout = WeekLayout(items: items, weekStart: Self.weekStart, timeZone: Self.seoul)
        #expect(layout.days[3].blocks.contains { $0.laneCount == 2 }, "Thursday: a class beside an event")
        #expect(layout.days[4].allDay.count == 3, "Friday: more all-day events than the strip has rows")
        #expect(layout.days[5].allDay.count == 1, "the two-day event reaches Saturday")
        #expect(layout.days.flatMap(\.blocks).contains { $0.height == 15 }, "a single 15-minute chunk")
        #expect(layout.days.flatMap(\.blocks).allSatisfy { !$0.continues && !$0.isContinuation })

        // The roles and the hidden corrector the detail sheet shows.
        let evaluations = items.compactMap { item -> Evaluation? in
            if case .evaluation(let evaluation) = item { return evaluation }
            return nil
        }
        #expect(Set(evaluations.map(\.role)) == [.corrector, .corrected])
        #expect(evaluations.contains { $0.role == .corrected && $0.correctorLogin == nil })
    }

    @Test(
        "whatever hour it hangs on, the pattern starts half an hour after it and ends inside the day",
        arguments: SampleAgenda.originHours)
    func staysInsideTheDay(originHour: Int) {
        let items = SampleAgenda.items(weekStart: Self.weekStart, originHour: originHour, timeZone: Self.seoul)
        let layout = WeekLayout(items: items, weekStart: Self.weekStart, timeZone: Self.seoul)
        let blocks = layout.days.flatMap(\.blocks)
        #expect(blocks.map(\.yStart).min() == originHour * 60 + 30)
        #expect(blocks.map(\.yEnd).max() == originHour * 60 + 255)
        #expect(originHour * 60 + 255 <= TimeRules.minutesPerDay)
        #expect(blocks.allSatisfy { !$0.continues && !$0.isContinuation })
    }

    @Test(
        "the single states of design.md §6",
        arguments: [
            (SampleAgenda.Variant.empty, [AgendaItem.Kind]()),
            (.slotWindowsOnly, [.slotWindow]),
            (.evaluations, [.classOccurrence, .evaluation, .event, .slotWindow]),
            (.conflicts, [.classOccurrence, .evaluation, .event, .slotWindow]),
            (.allDay, [.event, .slotWindow]),
        ]
    )
    func variants(variant: SampleAgenda.Variant, kinds: [AgendaItem.Kind]) {
        let items = SampleAgenda.items(variant, weekStart: Self.weekStart, timeZone: Self.seoul)
        #expect(Set(items.map(\.kind)) == Set(kinds))
        switch variant {
        case .slotWindowsOnly, .evaluations:
            #expect(items.allSatisfy { !$0.hasConflict })
        case .conflicts:
            #expect(items.filter(\.hasConflict).count == 2)
        case .allDay:
            // As on the server (`schedule.Conflicts`), an all-day event overlaps everything on its day: Friday's
            // slot window has the three, Wednesday's none.
            let windows = items.filter { $0.kind == .slotWindow }
            // Friday's window sits under three all-day events, which never conflict (data-model.md §6).
            #expect(windows.map(\.conflicts.count).sorted() == [0, 0])
            #expect(items.filter { $0.kind == .event }.allSatisfy { !$0.hasConflict })
        case .empty, .full, .dayEdges, .pastMidnight:
            break
        }
    }

    @Test("the early-and-late week has a class from 06:40 and an event until 23:30, both inside their day")
    func dayEdges() {
        let items = SampleAgenda.items(.dayEdges, weekStart: Self.weekStart, timeZone: Self.seoul)
        let layout = WeekLayout(items: items, weekStart: Self.weekStart, timeZone: Self.seoul)
        let blocks = layout.days.flatMap(\.blocks)
        #expect(blocks.contains { $0.yStart == 400 && $0.yEnd == 450 }, "a class from 06:40")
        #expect(blocks.contains { $0.yStart == 1350 && $0.yEnd == 1410 }, "an event until 23:30")
        #expect(blocks.allSatisfy { !$0.continues && !$0.isContinuation })
    }

    @Test("the past-midnight week cuts its night event in two, and the piece after midnight opens the whole day")
    func pastMidnight() {
        let items = SampleAgenda.items(.pastMidnight, weekStart: Self.weekStart, timeZone: Self.seoul)
        let layout = WeekLayout(items: items, weekStart: Self.weekStart, timeZone: Self.seoul)
        #expect(layout.days[3].blocks.contains { $0.continues && $0.yStart == 1380 && $0.yEnd == 1440 })
        #expect(layout.days[4].blocks.contains { $0.isContinuation && $0.yStart == 0 && $0.yEnd == 30 })
    }

    @Test("the fake server's answer is cut to the range, in the server's order, with ids that differ by week")
    func agendaForRange() {
        let from = TimeRules.weekStart(Self.weekStart, offsetBy: -1, in: Self.seoul)
        let to = TimeRules.weekStart(Self.weekStart, offsetBy: 3, in: Self.seoul)
        let now = Self.at(7, 12)
        let agenda = SampleAgenda.agenda(
            from: from, to: to, now: now, originHour: 12, timeZone: Self.seoul,
            lastSyncAt: now.addingTimeInterval(-120))
        #expect(agenda.from == from)
        #expect(agenda.to == to)
        #expect(agenda.generated_at == now)
        #expect(agenda.last_sync_at == now.addingTimeInterval(-120))

        let week = SampleAgenda.items(weekStart: Self.weekStart, originHour: 12, timeZone: Self.seoul)
        #expect(agenda.items.count == 4 * week.count)
        let starts = agenda.items.map { AgendaStore.bounds(of: $0).start }
        #expect(starts == starts.sorted())
        let items = agenda.items.map(AgendaItem.init)
        #expect(Set(items.map(\.id)).count == items.count)

        // Tuesday afternoon to Wednesday afternoon: only what touches those 24 hours.
        let day = SampleAgenda.agenda(
            from: Self.at(6, 13), to: Self.at(7, 13), now: now, originHour: 12, timeZone: Self.seoul, lastSyncAt: nil)
        #expect(day.last_sync_at == nil, "an account without a sync")
        #expect(day.items.map(AgendaItem.init).map(\.displayTitle) == ["Dentist", "Open slot", "Open slot"])
        let nothing = SampleAgenda.agenda(
            from: to, to: to, now: now, originHour: 12, timeZone: Self.seoul, lastSyncAt: nil)
        #expect(nothing.items.isEmpty)
    }

    @Test("a week in a zone with summer time keeps its wall-clock times")
    func wallClockAcrossDST() {
        let weekStart = Self.at(19, 0, in: Self.paris)
        let items = SampleAgenda.items(weekStart: weekStart, originHour: 9, timeZone: Self.paris)
        let layout = WeekLayout(items: items, weekStart: weekStart, timeZone: Self.paris)
        #expect(layout.days[0].blocks.first?.yStart == 570)
        #expect(layout.days[5].blocks.first?.yStart == 570, "Saturday, the day before the clocks go back")
    }

    @Test(
        "whenever the app is started, Upcoming has an open slot and the Philosophers evaluation",
        arguments: [
            (5, 0, 0), (5, 9, 0), (6, 14, 30), (7, 23, 59), (8, 17, 0), (9, 12, 0), (10, 3, 0), (11, 21, 59),
            (11, 23, 59),
        ]
    )
    func upcomingAlwaysHasRows(day: Int, hour: Int, minute: Int) {
        let now = Self.at(day, hour, minute)
        let weekStarts = AgendaStore.defaultWeekStarts(now: now, timeZone: Self.seoul)
        let from = weekStarts[0]
        let to = TimeRules.weekRange(start: weekStarts[weekStarts.count - 1], in: Self.seoul).upperBound
        let agenda = SampleAgenda.agenda(
            from: from, to: to, now: now, originHour: SampleAgenda.originHour(now: now, timeZone: Self.seoul),
            timeZone: Self.seoul, lastSyncAt: nil)
        let sections = UpcomingSections.make(items: agenda.items.map(AgendaItem.init), now: now, timeZone: Self.seoul)
        let titles = sections.flatMap(\.items).map(\.displayTitle)
        #expect(titles.contains("Open slot"))
        #expect(titles.contains("Philosophers"))
    }

    // MARK: - The fake server

    /// A client of the fake server that sends `token`, as the app's does once it holds a session.
    static func client(_ transport: UITestTransport, token: String?) throws -> Client {
        Client(
            serverURL: try #require(URL(string: "https://uitest.invalid/v1")),
            configuration: APIClientFactory.configuration, transport: transport,
            middlewares: [AuthMiddleware(token: { token }, onUnauthorized: { _ in })])
    }

    @Test("the evaluations name whoever the agenda belongs to")
    func itemsNameTheUser() {
        func logins(_ login: String) -> Set<String> {
            let items = SampleAgenda.items(weekStart: Self.weekStart, timeZone: Self.seoul, login: login)
            return Set(
                items.flatMap { item -> [String] in
                    guard case .evaluation(let evaluation) = item else { return [] }
                    return evaluation.correctedLogins + [evaluation.correctorLogin].compactMap { $0 }
                })
        }
        #expect(logins(SampleAgenda.demoLogin) == ["demo", "student2", "student3"])
        #expect(logins(SampleAgenda.studentLogin) == ["student1", "student2", "student3"])
    }

    @Test("launch arguments choose how -uiTesting starts")
    func options() {
        #expect(UITestOptions(arguments: ["SlotRemind", "-uiTesting"]) == UITestOptions())
        #expect(!UITestOptions(arguments: ["-uiTesting"]).startsSignedIn)
        #expect(UITestOptions(arguments: ["-uiTesting", "-uiTestSignedIn"]).startsSignedIn)
        #expect(UITestOptions(arguments: ["-uiTesting", "-uiTestSignedIn"]).scenario == nil)

        let paused = UITestOptions(arguments: ["-uiTesting", "-uiTestSignedIn", "-uiTestScenario", "paused"])
        #expect(paused == UITestOptions(startsSignedIn: true, scenario: .paused))
        #expect(UITestOptions(arguments: ["-uiTestScenario", "timezone"]).scenario == .timeZone)
        #expect(UITestOptions(arguments: ["-uiTestScenario", "offline"]).scenario == .offline)
        #expect(UITestOptions(arguments: ["-uiTestScenario", "nonsense"]).scenario == nil)
        #expect(UITestOptions(arguments: ["-uiTestScenario"]).scenario == nil)
    }

    @Test("the fake server answers getAgenda for the range it is asked for, and rejects a range without one")
    func transportAgenda() async throws {
        let transport = UITestTransport(now: Self.at(6, 14, 30), timeZone: Self.seoul)
        #expect(transport.originHour == 15, "the hour after 14:30")
        let client = try Self.client(transport, token: UITestTransport.sessionToken)

        let to = TimeRules.weekStart(Self.weekStart, offsetBy: 1, in: Self.seoul)
        let agenda = try await client.getAgenda(.init(query: .init(from: Self.weekStart, to: to))).ok.body.json
        #expect(agenda.from == Self.weekStart)
        #expect(agenda.to == to)
        let expected = SampleAgenda.items(
            weekStart: Self.weekStart, originHour: 15, timeZone: Self.seoul, login: SampleAgenda.studentLogin)
        #expect(agenda.items.map(AgendaItem.init) == expected)
        let lastSyncAt = try #require(agenda.last_sync_at)
        #expect(abs(lastSyncAt.timeIntervalSinceNow + UITestTransport.lastSyncAge) < 5, "synced two minutes ago")

        guard case .badRequest = try await client.getAgenda(.init(query: .init(from: to, to: Self.weekStart))) else {
            Issue.record("a reversed range was not rejected")
            return
        }
    }

    @Test("the reviewer login gives the demo account in the device's zone: no sync, no sync time")
    func transportDemoAccount() async throws {
        let transport = UITestTransport(now: Self.at(6, 14, 30), timeZone: Self.paris)
        let session = try await Self.client(transport, token: nil)
            .demoLogin(.init(body: .json(.init(code: "anything")))).ok.body.json
        #expect(session.session_token == UITestTransport.demoSessionToken)
        #expect(session.expires_at == UITestTransport.sessionExpiry)

        let client = try Self.client(transport, token: session.session_token)
        let user = User(try await client.getMe(.init()).ok.body.json)
        #expect(user == User(session.user))
        #expect(user.login == "demo")
        #expect(user.isDemo)
        #expect(user.timeZoneIdentifier == "Europe/Paris")
        guard case .undocumented(let status, _) = try await client.getSyncStatus(.init()) else {
            Issue.record("the demo account answered a sync status")
            return
        }
        #expect(status == 404)

        let to = TimeRules.weekStart(Self.weekStart, offsetBy: 1, in: Self.paris)
        let agenda = try await client.getAgenda(.init(query: .init(from: Self.weekStart, to: to))).ok.body.json
        #expect(agenda.last_sync_at == nil)
        #expect(!agenda.items.isEmpty)
    }

    @Test("a 42 login gives a regular student whose sync ran two minutes ago")
    func transportStudentAccount() async throws {
        let transport = UITestTransport(now: Self.at(6, 14, 30), timeZone: Self.paris)
        let session = try await Self.client(transport, token: nil)
            .exchangeLoginCode(.init(body: .json(.init(code: "anything")))).ok.body.json
        #expect(session.session_token == UITestTransport.sessionToken)

        let client = try Self.client(transport, token: session.session_token)
        let user = User(try await client.getMe(.init()).ok.body.json)
        #expect(user == User(session.user))
        #expect(user.login == "student1")
        #expect(!user.isDemo)
        #expect(user.timeZoneIdentifier == "Europe/Paris")

        let status = try await client.getSyncStatus(.init()).ok.body.json
        #expect(status.paused_reason == nil)
        #expect(!status.requested)
        let requested = try await client.requestSync(.init()).accepted.body.json
        #expect(!requested.requested, "the server ran one within the last minute")
    }

    @Test("-uiTestSignedIn starts with the session and the profile an earlier 42 login would have left")
    func startsSignedIn() async {
        let signedOut = AppDependencies.makeUITesting()
        #expect(signedOut.session.state == .signedOut(nil))

        let stores = AppDependencies.makeUITesting(options: UITestOptions(startsSignedIn: true))
        let user = stores.session.state.user
        #expect(user?.login == "student1")
        #expect(user?.isDemo == false)
        #expect(user?.timeZoneIdentifier == TimeZone.current.identifier)

        // The restored session works against the fake server: the profile refreshes and the agenda loads.
        await stores.session.refresh()
        #expect(stores.session.state.user == user)
        if let user {
            await stores.agenda.refresh(user: user, trigger: .launch)
        }
        #expect(stores.agenda.weeks.count == 4)
        #expect(stores.agenda.timeZoneMismatch == nil)
        #expect(stores.agenda.lastRefresh == .requested(false))
        #expect(stores.agenda.syncState.lastSyncAt != nil)
        #expect(stores.agenda.allItems.contains { $0.displayTitle == "Philosophers" })
    }

    // MARK: - Scenarios

    static func signedIn(_ scenario: UITestOptions.Scenario) throws -> (stores: AppDependencies.Stores, user: User) {
        let stores = AppDependencies.makeUITesting(options: UITestOptions(startsSignedIn: true, scenario: scenario))
        return (stores, try #require(stores.session.state.user))
    }

    @Test("the paused scenario refuses a sync request and says why, before and after signing in again")
    func pausedScenario() async throws {
        let (stores, user) = try Self.signedIn(.paused)
        await stores.agenda.refresh(user: user, trigger: .launch)
        #expect(stores.agenda.lastRefresh == .failed(.syncPaused))
        #expect(stores.agenda.weeks.count == 4)
        guard case .paused(let lastSyncAt?) = stores.agenda.syncState else {
            Issue.record("the sync is not paused: \(stores.agenda.syncState)")
            return
        }
        #expect(lastSyncAt.timeIntervalSinceNow < -86_400, "nothing was synced for days")

        await stores.agenda.refresh(user: user, trigger: .relogin)
        guard case .paused = stores.agenda.syncState else {
            Issue.record("the status no longer says paused: \(stores.agenda.syncState)")
            return
        }
    }

    @Test("the time zone scenario puts the account in a zone at another offset, until updateMe moves it")
    func timeZoneScenario() async throws {
        let (stores, user) = try Self.signedIn(.timeZone)
        let device = TimeZone.current
        let server = try #require(TimeZone(identifier: user.timeZoneIdentifier))
        #expect(server.secondsFromGMT() != device.secondsFromGMT())
        await stores.agenda.refresh(user: user, trigger: .launch)
        #expect(stores.agenda.timeZoneMismatch?.server == server)

        #expect(await stores.session.updateTimeZone(to: "Mars/Olympus_Mons") == .failure(.validation([:])))
        #expect(stores.session.state.user == user)

        let moved = try await stores.session.updateTimeZone(to: device.identifier).get()
        #expect(moved.timeZoneIdentifier == device.identifier)
        await stores.agenda.reloadAfterServerZoneChange(user: moved)
        #expect(stores.agenda.timeZoneMismatch == nil)
        #expect(stores.agenda.weeks.count == 4)
        await stores.session.refresh()
        #expect(stores.session.state.user == moved, "the server remembers the zone it was given")
    }

    @Test("the offline scenario answers one agenda and then nothing")
    func offlineScenario() async throws {
        let (stores, user) = try Self.signedIn(.offline)
        await stores.agenda.refresh(user: user, trigger: .launch)
        #expect(stores.agenda.weeks.count == 4)
        let lastSyncAt = try #require(stores.agenda.syncState.lastSyncAt)
        #expect(stores.agenda.syncState == .synced(lastSyncAt: lastSyncAt))

        await stores.agenda.refresh(user: user, trigger: .pullToRefresh)
        #expect(stores.agenda.syncState == .offline(lastSyncAt: lastSyncAt))
        #expect(stores.agenda.lastRefresh == .failed(.network))
        #expect(stores.agenda.weeks.count == 4, "what was loaded stays on screen")
        await stores.session.refresh()
        #expect(stores.session.state.user == user, "a profile that cannot be refreshed keeps the session")
    }
}
