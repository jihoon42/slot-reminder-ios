import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The events behind the `-uiTesting` server (docs/app-ios.md §9): the sample week's events seeded into memory,
/// the server's rules it keeps for writes, the conflicts the 42 items get from events, and the way the agenda
/// follows what the event editor writes.
@MainActor
@Suite("Sample events")
struct SampleEventsTests {
    nonisolated static let seoul = SampleAgendaTests.seoul
    nonisolated static let paris = SampleAgendaTests.paris
    /// Wednesday 2026-10-07 12:00 KST.
    nonisolated static let now = SampleAgendaTests.at(7, 12)
    nonisolated static let weekStart = SampleAgendaTests.weekStart
    nonisolated static let weekEnd = TimeRules.weekStart(weekStart, offsetBy: 1, in: seoul)

    nonisolated static func server(allDayZone: TimeZone = seoul) -> FakeEventServer {
        FakeEventServer(originHour: 9, timeZone: seoul, allDayZone: allDayZone)
    }

    nonisolated static func input(
        _ title: String, from: Date, to: Date, allDay: Bool? = nil, location: String? = nil, memo: String? = nil,
        color: String? = nil
    ) -> Components.Schemas.PersonalEventInput {
        .init(
            title: title, starts_at: from, ends_at: to, all_day: allDay, location: location, memo: memo,
            color: color)
    }

    // MARK: - Seeding

    @Test("a week's events are the sample's, seeded once, in the server's order")
    func seeding() {
        var server = Self.server()
        let events = server.events(from: Self.weekStart, to: Self.weekEnd)
        #expect(events.map(\.title) == ["Dentist", "Study group", "Hackathon", "Rent due", "Laundry", "Gym"])
        let pattern = SampleAgenda.items(weekStart: Self.weekStart, timeZone: Self.seoul).compactMap { item in
            if case .event(let event) = item { return event.id }
            return nil
        }
        #expect(events.map(\.id).sorted() == pattern.sorted(), "the same ids as the pattern")
        #expect(server.events(from: Self.weekStart, to: Self.weekEnd).count == 6, "seeded once")
        #expect(
            server.events(from: Self.weekStart, to: TimeRules.weekStart(Self.weekStart, offsetBy: 2, in: Self.seoul))
                .count == 12)
        #expect(Set(server.events).count == 12)

        // Tuesday noon to Wednesday noon: what touches those 24 hours.
        let slice = server.events(from: SampleAgendaTests.at(6, 12), to: SampleAgendaTests.at(7, 12))
        #expect(slice.map(\.title) == ["Dentist"])
        #expect(server.events(from: SampleAgendaTests.at(6, 13), to: SampleAgendaTests.at(7, 12)).isEmpty, "half-open")
    }

    @Test("an all-day event never conflicts, as on the server; a timed one over the same hours does")
    func allDayConflicts() throws {
        // Monday's evaluation hangs an hour after the origin; an all-day event over Monday covers it.
        let items = SampleAgenda.items(.conflicts, weekStart: Self.weekStart, timeZone: Self.seoul)
        let evaluation = try #require(items.first { $0.kind == .evaluation })
        let monday = Components.Schemas.PersonalEvent(
            _type: .event, id: 77, title: "Retreat", starts_at: Self.weekStart,
            ends_at: TimeRules.day(Self.weekStart, offsetBy: 1, in: Self.seoul), all_day: true)
        let withAllDay = SampleAgenda.week(
            start: Self.weekStart, originHour: 9, timeZone: Self.seoul, variant: .conflicts, events: [monday]
        ).map(AgendaItem.init)
        let marked = try #require(withAllDay.first { $0.id == evaluation.id })
        #expect(
            marked.conflicts.map(\.title) == ["Operating systems"], "the class stays, the all-day event is left out")
        // Timed over the same day, it does conflict — listed by start: the retreat begins at midnight.
        var timed = monday
        timed.all_day = false
        let withTimed = SampleAgenda.week(
            start: Self.weekStart, originHour: 9, timeZone: Self.seoul, variant: .conflicts, events: [timed]
        ).map(AgendaItem.init)
        #expect(
            try #require(withTimed.first { $0.id == evaluation.id }).conflicts.map(\.title) == [
                "Retreat", "Operating systems",
            ])
    }

    @Test("the all-day events are seeded on the account's midnights, not the device's")
    func seededAllDayZone() throws {
        var seoul = Self.server()
        var paris = Self.server(allDayZone: Self.paris)
        let inSeoul = try #require(
            seoul.events(from: Self.weekStart, to: Self.weekEnd).first { $0.title == "Hackathon" })
        let inParis = try #require(
            paris.events(from: Self.weekStart, to: Self.weekEnd).first { $0.title == "Hackathon" })
        #expect(inSeoul.starts_at == SampleAgendaTests.at(9, 0) && inSeoul.ends_at == SampleAgendaTests.at(11, 0))
        #expect(inParis.starts_at == SampleAgendaTests.at(9, 0, in: Self.paris))
        #expect(inParis.ends_at == SampleAgendaTests.at(11, 0, in: Self.paris))
    }

    // MARK: - Writes

    @Test("an event is created, changed whole and deleted; what is not there is a 404")
    func crud() throws {
        var server = Self.server()
        _ = server.events(from: Self.weekStart, to: Self.weekEnd)
        let created = try server.create(
            Self.input(
                " Board games ", from: SampleAgendaTests.at(11, 13), to: SampleAgendaTests.at(11, 14),
                location: "Cluster 1", color: "#F4D2EE"),
            zone: Self.seoul)
        #expect(created.id == 5000 && created.title == "Board games" && created.all_day == false)
        #expect(server.events(from: Self.weekStart, to: Self.weekEnd).map(\.title).last == "Board games")

        let changed = try server.update(
            id: created.id, Self.input("Chess", from: SampleAgendaTests.at(11, 15), to: SampleAgendaTests.at(11, 16)),
            zone: Self.seoul)
        #expect(changed.id == created.id && changed.title == "Chess")
        #expect(changed.location == nil && changed.color == nil, "the whole event is replaced")
        #expect(server.events(from: Self.weekStart, to: Self.weekEnd).filter { $0.id == created.id }.count == 1)

        try server.delete(id: created.id)
        #expect(!server.events(from: Self.weekStart, to: Self.weekEnd).contains { $0.id == created.id })
        #expect(throws: FakeEventServer.Rejection.notFound) { try server.delete(id: created.id) }
        #expect(throws: FakeEventServer.Rejection.notFound) {
            try server.update(
                id: 99, Self.input("x", from: SampleAgendaTests.at(11, 15), to: SampleAgendaTests.at(11, 16)),
                zone: Self.seoul)
        }
        let next = try server.create(
            Self.input("Again", from: SampleAgendaTests.at(11, 13), to: SampleAgendaTests.at(11, 14)), zone: Self.seoul)
        #expect(next.id == 5001, "ids are never reused")
    }

    nonisolated static let longTitle = String(repeating: "t", count: 201)
    nonisolated static let longLocation = String(repeating: "l", count: 201)
    nonisolated static let longMemo = String(repeating: "m", count: 2001)
    nonisolated static let validationCases: [(Components.Schemas.PersonalEventInput, Set<String>)] = [
        (input("", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 11)), ["title"]),
        (input("  ", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 11)), ["title"]),
        (input(longTitle, from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 11)), ["title"]),
        (input("x", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 10)), ["ends_at"]),
        (input("x", from: SampleAgendaTests.at(7, 11), to: SampleAgendaTests.at(7, 10)), ["ends_at"]),
        (input("x", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(8, 0), allDay: true), ["all_day"]),
        // Midnights of Paris are not midnights of Seoul.
        (
            input(
                "x", from: SampleAgendaTests.at(7, 0, in: paris), to: SampleAgendaTests.at(8, 0, in: paris),
                allDay: true), ["all_day"]
        ),
        // The bounds are not looked at while something else is wrong, as on the server.
        (input("", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(8, 0), allDay: true), ["title"]),
        (
            input("x", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 11), location: longLocation),
            ["location"]
        ),
        (input("x", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 11), memo: longMemo), ["memo"]),
        (input("x", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 11), color: "red"), ["color"]),
        (
            input(
                "", from: SampleAgendaTests.at(7, 11), to: SampleAgendaTests.at(7, 10), location: longLocation,
                memo: longMemo, color: "#12345"), ["title", "ends_at", "location", "memo", "color"]
        ),
    ]

    @Test("an event input is checked as the server checks it, with the server's keys", arguments: validationCases)
    func validation(input: Components.Schemas.PersonalEventInput, keys: Set<String>) {
        do {
            _ = try FakeEventServer.validated(input, zone: Self.seoul)
            Issue.record("accepted")
        } catch let rejection as FakeEventServer.Rejection {
            guard case .validation(let details) = rejection else {
                Issue.record("not a 400: \(rejection)")
                return
            }
            #expect(Set(details.keys) == keys)
        } catch {
            Issue.record("unexpected: \(error)")
        }
    }

    @Test("texts are trimmed and blanks become null; an all-day event on the account's midnights passes")
    func accepted() throws {
        let timed = try FakeEventServer.validated(
            Self.input(
                " Dentist ", from: SampleAgendaTests.at(7, 10), to: SampleAgendaTests.at(7, 11), location: "  ",
                memo: " m ", color: " #fbd5dc "),
            zone: Self.seoul)
        #expect(timed.title == "Dentist" && timed.location == nil && timed.memo == "m" && timed.color == "#fbd5dc")
        #expect(timed.all_day == false, "a missing all_day is false")

        let allDay = try FakeEventServer.validated(
            Self.input("x", from: SampleAgendaTests.at(7, 0), to: SampleAgendaTests.at(9, 0), allDay: true),
            zone: Self.seoul)
        #expect(allDay.all_day == true)
        let inParis = try FakeEventServer.validated(
            Self.input(
                "x", from: SampleAgendaTests.at(7, 0, in: Self.paris), to: SampleAgendaTests.at(8, 0, in: Self.paris),
                allDay: true),
            zone: Self.paris)
        #expect(inParis.all_day == true)
    }

    @Test("midnight is 00:00:00 of the zone")
    func midnight() {
        #expect(FakeEventServer.isMidnight(SampleAgendaTests.at(7, 0), in: Self.seoul))
        #expect(!FakeEventServer.isMidnight(SampleAgendaTests.at(7, 0), in: Self.paris))
        #expect(!FakeEventServer.isMidnight(SampleAgendaTests.at(7, 0).addingTimeInterval(30), in: Self.seoul))
        #expect(!FakeEventServer.isMidnight(SampleAgendaTests.at(7, 0, 1), in: Self.seoul))
    }

    // MARK: - Conflicts

    @Test("the 42 items' conflicts come from the classes and the events, a class first when they start together")
    func conflicts() throws {
        let items = SampleAgenda.items(weekStart: Self.weekStart, timeZone: Self.seoul)
        let window = try #require(items.first { $0.kind == .slotWindow && $0.hasConflict })
        #expect(window.conflicts.map(\.title) == ["Dentist"])
        #expect(window.conflicts[0].kind == .event)
        let evaluation = try #require(items.first { $0.kind == .evaluation && $0.hasConflict })
        #expect(evaluation.conflicts.map(\.kind) == [.classOccurrence])

        // An evaluation over a class and an event that begin together, and an event that ends as it begins.
        let week = SampleAgenda.week(start: Self.weekStart, originHour: 9, timeZone: Self.seoul, variant: .conflicts)
        let cases = week.compactMap { item -> Components.Schemas.Evaluation? in
            if case .evaluation(let evaluation) = item { return evaluation }
            return nil
        }
        let philosophers = try #require(cases.first)
        let together = Components.Schemas.PersonalEvent(
            _type: .event, id: 900, title: "Together", starts_at: philosophers.begin_at.addingTimeInterval(-1800),
            ends_at: philosophers.end_at, all_day: false)
        let before = Components.Schemas.PersonalEvent(
            _type: .event, id: 901, title: "Before", starts_at: philosophers.begin_at.addingTimeInterval(-3600),
            ends_at: philosophers.begin_at, all_day: false)
        let merged = SampleAgenda.withConflicts(week + [.event(together), .event(before)])
        let marked = try #require(
            merged.compactMap { item -> Components.Schemas.Evaluation? in
                if case .evaluation(let evaluation) = item { return evaluation }
                return nil
            }.first)
        #expect(marked.conflicts.map(\.title) == ["Operating systems", "Together"])
        #expect(marked.conflicts.map(\._type) == [._class, .event])
    }

    // MARK: - Over HTTP

    @Test("the event operations answer over HTTP, the agenda follows them, and a slot window gets its conflict")
    func transport() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let client = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        func agenda() async throws -> [AgendaItem] {
            try await client.getAgenda(.init(query: .init(from: Self.weekStart, to: Self.weekEnd))).ok.body.json.items
                .map(AgendaItem.init)
        }
        let before = try await agenda()
        #expect(
            before.filter { $0.kind == .event }.map(\.displayTitle).sorted() == [
                "Dentist", "Gym", "Hackathon", "Laundry", "Rent due", "Study group",
            ])
        // Wednesday's slot window hangs half an hour after the origin hour, which the server took from `now`.
        let origin = transport.originHour
        let windowStart = Int(SampleAgendaTests.at(7, origin, 30).timeIntervalSince1970)
        let window = try #require(before.first { $0.id == "slot_window:\(windowStart)" })
        #expect(!window.hasConflict, "Wednesday's window is open over nothing")

        // Coffee during Wednesday's slot window.
        let created = try await client.createEvent(
            .init(
                body: .json(
                    Self.input(
                        "Coffee", from: SampleAgendaTests.at(7, origin, 45),
                        to: SampleAgendaTests.at(7, origin + 1, 15),
                        location: "Café")))
        ).created.body.json
        #expect(created.title == "Coffee" && created.id >= 5000)
        let with = try await agenda()
        #expect(with.contains { $0.id == "event:\(created.id)" })
        let marked = try #require(with.first { $0.id == window.id })
        #expect(marked.conflicts.map(\.title) == ["Coffee"], "the window has its conflict now")

        // Moved to Sunday: the window is clear again, and the whole event was replaced.
        let moved = try await client.updateEvent(
            .init(
                path: .init(eventId: created.id),
                body: .json(Self.input("Coffee", from: SampleAgendaTests.at(11, 9), to: SampleAgendaTests.at(11, 10))))
        ).ok.body.json
        #expect(moved.location == nil)
        let after = try await agenda()
        #expect(try #require(after.first { $0.id == window.id }).conflicts.isEmpty)

        let deletion = try await client.deleteEvent(.init(path: .init(eventId: created.id)))
        guard case .noContent = deletion else {
            Issue.record("no 204: \(deletion)")
            return
        }
        #expect(try await agenda().contains { $0.id == "event:\(created.id)" } == false)

        let gone = try await client.updateEvent(
            .init(
                path: .init(eventId: created.id),
                body: .json(Self.input("x", from: SampleAgendaTests.at(11, 9), to: SampleAgendaTests.at(11, 10)))))
        guard case .notFound = gone else {
            Issue.record("no 404: \(gone)")
            return
        }

        // A 400 as the app reads it: an all-day event on another zone's midnights.
        let refused = try await client.createEvent(
            .init(
                body: .json(
                    Self.input(
                        "x", from: SampleAgendaTests.at(7, 0, in: Self.paris),
                        to: SampleAgendaTests.at(8, 0, in: Self.paris),
                        allDay: true))))
        guard case .badRequest(let badRequest) = refused else {
            Issue.record("no 400: \(refused)")
            return
        }
        guard case .validation(let details) = APIFailure(try badRequest.body.json) else {
            Issue.record("not a validation failure")
            return
        }
        #expect(Set(details.keys) == ["all_day"])

        // On the account's midnights it passes and reaches the all-day strip.
        let allDay = try await client.createEvent(
            .init(
                body: .json(
                    Self.input(
                        "Retreat", from: SampleAgendaTests.at(11, 0), to: SampleAgendaTests.at(12, 0), allDay: true)))
        ).created.body.json
        #expect(allDay.all_day == true)
        #expect(try await agenda().contains { $0.id == "event:\(allDay.id)" && $0.isAllDay })
    }

    @Test("each account has its own events, and the time zone scenario's student lives in another zone")
    func accounts() async throws {
        let transport = UITestTransport(
            options: UITestOptions(scenario: .timeZone), now: Self.now, timeZone: Self.seoul)
        let student = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        let demo = try SampleAgendaTests.client(transport, token: UITestTransport.demoSessionToken)
        let zone = try #require(TimeZone(identifier: transport.studentZoneIdentifier))
        #expect(zone.secondsFromGMT(for: Self.now) != Self.seoul.secondsFromGMT(for: Self.now))

        let created = try await student.createEvent(
            .init(body: .json(Self.input("Mine", from: SampleAgendaTests.at(11, 9), to: SampleAgendaTests.at(11, 10))))
        ).created.body.json
        func titles(_ client: Client) async throws -> [String] {
            try await client.getAgenda(.init(query: .init(from: Self.weekStart, to: Self.weekEnd))).ok.body.json.items
                .map(AgendaItem.init).filter { $0.kind == .event }.map(\.displayTitle)
        }
        #expect(try await titles(student).contains("Mine"))
        #expect(try await titles(demo).contains("Mine") == false)
        _ = created

        // The student's all-day events were stored on that zone's midnights; a new one must be too.
        let hackathon = try #require(
            try await student.getAgenda(.init(query: .init(from: Self.weekStart, to: Self.weekEnd))).ok.body.json.items
                .map(AgendaItem.init).first { $0.displayTitle == "Hackathon" })
        #expect(FakeEventServer.isMidnight(hackathon.startsAt, in: zone))
        #expect(!FakeEventServer.isMidnight(hackathon.startsAt, in: Self.seoul))
        let refused = try await student.createEvent(
            .init(
                body: .json(
                    Self.input("x", from: SampleAgendaTests.at(11, 0), to: SampleAgendaTests.at(12, 0), allDay: true))))
        guard case .badRequest = refused else {
            Issue.record("Seoul's midnights were accepted: \(refused)")
            return
        }
        let accepted = try await student.createEvent(
            .init(
                body: .json(
                    Self.input(
                        "y", from: SampleAgendaTests.at(11, 0, in: zone), to: SampleAgendaTests.at(12, 0, in: zone),
                        allDay: true))))
        guard case .created = accepted else {
            Issue.record("the account's midnights were refused: \(accepted)")
            return
        }
    }
}
