import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The sample sets behind the `-uiTesting` server (docs/app-ios.md §9), the server's rules it keeps in memory, and
/// the way its agenda follows what the Timetable tab writes.
@MainActor
@Suite("SampleTimetables")
struct SampleTimetablesTests {
    nonisolated static let seoul = SampleAgendaTests.seoul
    /// Wednesday 2026-10-07 12:00 KST.
    nonisolated static let now = SampleAgendaTests.at(7, 12)
    nonisolated static let weekStart = SampleAgendaTests.weekStart

    nonisolated static func sets(originHour: Int = 9) -> [Components.Schemas.Timetable] {
        SampleTimetables.sets(now: now, originHour: originHour, timeZone: seoul)
    }

    nonisolated static func cell(
        _ weekday: Int, _ start: Int, _ end: Int, room: String? = nil
    ) -> Components.Schemas.TimetableCellInput {
        .init(weekday: weekday, start_minute: start, end_minute: end, location: room)
    }

    nonisolated static func item(
        _ title: String, _ cells: [Components.Schemas.TimetableCellInput], color: String? = nil
    ) -> Components.Schemas.TimetableItemInput {
        .init(title: title, color: color, times: cells)
    }

    // MARK: - The sets

    @Test("three sets around the month of now — over, in use, to come — in the order of their first day")
    func threeSets() throws {
        let sets = Self.sets()
        #expect(sets.map(\.id) == [3, SampleTimetables.currentSetID, 2])
        #expect(sets.map(\.valid_from) == ["2026-03-01", "2026-09-01", "2027-01-01"])
        #expect(sets.map(\.valid_to) == ["2026-06-30", "2026-12-31", "2027-02-28"])
        let models = try sets.map(Timetable.init)
        let today = LocalDate(Self.now, in: Self.seoul)
        #expect(models.map { TimetableSections.period(of: $0, today: today) } == [.past, .current, .upcoming])
        #expect(models.allSatisfy { !$0.items.isEmpty })
        let ids = models.flatMap(\.items).map(\.id)
        #expect(Set(ids).count == ids.count)
        let cellIDs = models.flatMap(\.items).flatMap(\.cells).map(\.id)
        #expect(Set(cellIDs).count == cellIDs.count)
    }

    @Test("the set in use holds the sample week's classes, on half hours after the origin, and one class twice")
    func currentSet() throws {
        let current = try #require(Self.sets(originHour: 9).first { $0.id == SampleTimetables.currentSetID })
        #expect(current.items.map(\.title) == ["Operating systems", "Algorithms", "Networks"])
        let os = current.items[0]
        #expect(os.times.map(\.value1.weekday) == [1, 5])
        #expect(os.times.map(\.value1.start_minute) == [570, 660], "09:30 and 11:00 for an origin of 09:00")
        #expect(os.location == "B101" && os.times.allSatisfy { $0.value1.location == nil })
        #expect(current.items[1].color == nil, "the class without a colour")
        for cell in current.items.flatMap(\.times).map(\.value1) {
            #expect(cell.start_minute % 30 == 0 && cell.end_minute % 30 == 0)
        }
        let later = try #require(Self.sets(originHour: 15).first { $0.id == SampleTimetables.currentSetID })
        #expect(later.items[0].times[0].value1.start_minute == 930, "the origin moves the cells")
    }

    @Test("the past set has a class whose cells are in different rooms")
    func pastSet() throws {
        let past = try #require(Self.sets().first { $0.id == 3 })
        let physics = try #require(past.items.first { $0.title == "Physics" })
        #expect(physics.location == nil)
        #expect(physics.times.map(\.value1.location) == ["Lab 2", "C105"])
    }

    // MARK: - Expanding cells

    @Test("cells become occurrences on their days of the set's period, at their wall-clock minutes")
    func occurrences() {
        let weekEnd = TimeRules.weekStart(Self.weekStart, offsetBy: 1, in: Self.seoul)
        let classes = SampleTimetables.occurrences(
            of: Self.sets(), from: Self.weekStart, to: weekEnd, timeZone: Self.seoul)
        #expect(classes.map(\.title) == ["Operating systems", "Algorithms", "Networks", "Operating systems"])
        #expect(classes[0].starts_at == SampleAgendaTests.at(5, 9, 30))
        #expect(classes[0].ends_at == SampleAgendaTests.at(5, 11))
        #expect(classes[3].starts_at == SampleAgendaTests.at(9, 11), "Friday")
        #expect(classes[0].location == "B101" && classes[0].item_id == 1)
        #expect(classes[0].timetable_id == SampleTimetables.currentSetID)
        #expect(classes[1].color == nil)

        // A range inside one day: only what touches it.
        let afternoon = SampleTimetables.occurrences(
            of: Self.sets(), from: SampleAgendaTests.at(7, 12), to: SampleAgendaTests.at(7, 18), timeZone: Self.seoul)
        #expect(afternoon.map(\.title) == ["Algorithms"], "11:00–12:30 touches noon")
        let morning = SampleTimetables.occurrences(
            of: Self.sets(), from: SampleAgendaTests.at(7, 6), to: SampleAgendaTests.at(7, 11), timeZone: Self.seoul)
        #expect(morning.isEmpty, "11:00 is when the class starts: a half-open range")
    }

    @Test("a week outside every set's period has no classes; a past set's week has the past set's")
    func periods() {
        let august = SampleAgendaTests.weekStart.addingTimeInterval(-7 * 86_400 * 9)  // 2026-08-03
        let augustEnd = TimeRules.weekStart(august, offsetBy: 1, in: Self.seoul)
        #expect(
            SampleTimetables.occurrences(of: Self.sets(), from: august, to: augustEnd, timeZone: Self.seoul).isEmpty)

        let may = SampleAgendaTests.weekStart.addingTimeInterval(-7 * 86_400 * 22)  // 2026-05-04
        let mayEnd = TimeRules.weekStart(may, offsetBy: 1, in: Self.seoul)
        let classes = SampleTimetables.occurrences(of: Self.sets(), from: may, to: mayEnd, timeZone: Self.seoul)
        #expect(classes.map(\.title) == ["Calculus", "Physics", "Calculus", "Physics"])
        #expect(classes[1].location == "Lab 2" && classes[3].location == "C105", "each cell's own room")
    }

    @Test("a cell that ends at 24:00 ends at the next midnight")
    func midnight() {
        var set = Self.sets()[1]
        set.items = [
            .init(
                id: 9, timetable_id: set.id, title: "Night",
                times: [.init(value1: Self.cell(5, 1_380, 1_440), value2: .init(id: 90))]
            )
        ]
        let weekEnd = TimeRules.weekStart(Self.weekStart, offsetBy: 1, in: Self.seoul)
        let classes = SampleTimetables.occurrences(of: [set], from: Self.weekStart, to: weekEnd, timeZone: Self.seoul)
        #expect(classes.map(\.starts_at) == [SampleAgendaTests.at(9, 23)])
        #expect(classes.map(\.ends_at) == [SampleAgendaTests.at(10, 0)])
    }

    // MARK: - The server's rules

    @Test("a set is created, changed and deleted; what is not there is a 404")
    func setLifecycle() throws {
        var server = FakeTimetableServer(sets: Self.sets())
        let created = try server.create(
            .init(name: " Part-time job ", valid_from: "2026-10-07", valid_to: "2027-02-07"), now: Self.now)
        #expect(created.id >= 1_000 && created.name == "Part-time job" && created.items.isEmpty)
        #expect(server.sets.map(\.id) == [3, 1, created.id, 2], "by first day")

        let renamed = try server.update(
            id: created.id, .init(name: "Job", valid_from: "2026-01-01", valid_to: "2026-02-01"), now: Self.now)
        #expect(renamed.name == "Job")
        #expect(server.sets.map(\.id) == [created.id, 3, 1, 2], "moved to the front by its new first day")

        try server.delete(id: created.id)
        #expect(server.sets.count == 3)
        #expect(throws: FakeTimetableServer.Rejection.notFound) { try server.delete(id: created.id) }
        #expect(throws: FakeTimetableServer.Rejection.notFound) {
            try server.update(id: 99, .init(name: "x", valid_from: "2026-01-01", valid_to: "2026-01-02"), now: Self.now)
        }
    }

    nonisolated static let longName = String(repeating: "x", count: 101)
    nonisolated static let setCases: [(String, String, String, [String])] = [
        ("", "2026-09-01", "2026-12-31", ["name"]),
        (longName, "2026-09-01", "2026-12-31", ["name"]),
        ("Fall", "2026-12-31", "2026-09-01", ["valid_to"]),
        ("Fall", "2026-09-01", "2026-09-01", []),
        ("Fall", "not a day", "2026-09-01", ["valid_from"]),
        ("", "x", "y", ["name", "valid_from"]),
    ]

    @Test("a set input is checked as the server checks it", arguments: setCases)
    func setValidation(name: String, from: String, to: String, keys: [String]) {
        var server = FakeTimetableServer(sets: [])
        do {
            _ = try server.create(.init(name: name, valid_from: from, valid_to: to), now: Self.now)
            #expect(keys.isEmpty)
        } catch FakeTimetableServer.Rejection.validation(let details) {
            #expect(Set(details.keys) == Set(keys))
        } catch {
            Issue.record("unexpected: \(error)")
        }
    }

    @Test("a class is placed with its cells in order and new ids; a changed one keeps its id")
    func itemLifecycle() throws {
        var server = FakeTimetableServer(sets: Self.sets())
        let saturday = Self.item("Rust workshop", [Self.cell(6, 540, 630), Self.cell(2, 600, 690, room: "Lab")])
        let created = try server.createItem(in: SampleTimetables.currentSetID, saturday)
        #expect(created.id >= 1_000)
        #expect(created.times.map(\.value1.weekday) == [2, 6], "by day, then by start")
        #expect(created.times.map(\.value1.location) == ["Lab", nil])
        #expect(Set(created.times.map(\.value2.id)).count == 2)
        #expect(server.sets[1].items.map(\.id).contains(created.id))

        let replaced = try server.replaceItem(
            id: created.id, in: SampleTimetables.currentSetID, Self.item("Rust", [Self.cell(7, 600, 660)]))
        #expect(replaced.id == created.id && replaced.title == "Rust")
        #expect(replaced.times.count == 1 && replaced.times[0].value2.id != created.times[0].value2.id)

        try server.deleteItem(id: created.id, in: SampleTimetables.currentSetID)
        #expect(!server.sets[1].items.map(\.id).contains(created.id))
        #expect(throws: FakeTimetableServer.Rejection.notFound) {
            try server.deleteItem(id: created.id, in: SampleTimetables.currentSetID)
        }
        #expect(throws: FakeTimetableServer.Rejection.notFound) {
            try server.createItem(in: 99, saturday)
        }
        #expect(throws: FakeTimetableServer.Rejection.notFound) {
            try server.replaceItem(id: 1, in: 2, saturday)
        }
    }

    @Test("cells of one set never overlap on a day: half-open, and the 409 names the cell that could not go in")
    func overlapRule() throws {
        var server = FakeTimetableServer(sets: Self.sets(originHour: 9))
        let set = SampleTimetables.currentSetID
        // Operating systems is Monday 09:30–11:00.
        #expect(throws: FakeTimetableServer.Rejection.overlap(weekday: 1, startMinute: 600, endMinute: 660)) {
            try server.createItem(in: set, Self.item("x", [Self.cell(1, 600, 660)]))
        }
        #expect(throws: FakeTimetableServer.Rejection.overlap(weekday: 1, startMinute: 540, endMinute: 571)) {
            try server.createItem(in: set, Self.item("x", [Self.cell(1, 540, 571)]))
        }
        _ = try server.createItem(in: set, Self.item("before", [Self.cell(1, 480, 570)]))
        _ = try server.createItem(in: set, Self.item("after", [Self.cell(1, 660, 720)]))
        _ = try server.createItem(in: set, Self.item("another day", [Self.cell(2, 570, 660)]))
        _ = try server.createItem(in: 2, Self.item("another set", [Self.cell(1, 570, 660)]))

        // Two cells of one class that overlap each other: the later one, in the server's order, is the 409.
        #expect(throws: FakeTimetableServer.Rejection.overlap(weekday: 3, startMinute: 800, endMinute: 900)) {
            try server.createItem(in: set, Self.item("x", [Self.cell(3, 800, 900), Self.cell(3, 780, 810)]))
        }
        #expect(server.sets[1].items.map(\.title).contains("x") == false, "nothing of a refused class is kept")

        // A moved cell never collides with where it was.
        let moved = try server.replaceItem(id: 1, in: set, Self.item("Operating systems", [Self.cell(1, 600, 660)]))
        #expect(moved.times[0].value1.start_minute == 600)
        #expect(throws: FakeTimetableServer.Rejection.overlap(weekday: 1, startMinute: 570, endMinute: 630)) {
            try server.replaceItem(id: 2, in: set, Self.item("Algorithms", [Self.cell(1, 570, 630)]))
        }
    }

    nonisolated static let monday = cell(1, 540, 630)
    nonisolated static let longTitle = String(repeating: "한", count: 201)
    nonisolated static let longRoom = String(repeating: "x", count: 201)
    nonisolated static let itemCases: [(String, [Components.Schemas.TimetableCellInput], String?, [String])] = [
        ("", [monday], nil, ["title"]),
        (longTitle, [monday], nil, ["title"]),
        ("x", [], nil, ["times"]),
        ("x", Array(repeating: monday, count: 15), nil, ["times"]),
        ("x", [cell(0, 540, 630)], nil, ["times[0].weekday"]),
        ("x", [monday, cell(2, 600, 600)], nil, ["times[1]"]),
        ("x", [cell(1, -1, 630)], nil, ["times[0]"]),
        ("x", [cell(1, 540, 1_441)], nil, ["times[0]"]),
        ("x", [cell(1, 540, 630, room: longRoom)], nil, ["times[0].location"]),
        ("x", [monday], "red", ["color"]),
        ("x", [monday], "#C9E6F8", []),
    ]

    @Test("a class input is checked as the server checks it, with the server's keys", arguments: itemCases)
    func itemValidation(title: String, cells: [Components.Schemas.TimetableCellInput], color: String?, keys: [String]) {
        var server = FakeTimetableServer(sets: Self.sets())
        do {
            _ = try server.createItem(in: 2, Self.item(title, cells, color: color))
            #expect(keys.isEmpty)
        } catch FakeTimetableServer.Rejection.validation(let details) {
            #expect(Set(details.keys) == Set(keys))
        } catch {
            Issue.record("unexpected: \(error)")
        }
    }

    @Test("texts are trimmed and blanks become null, as on the server")
    func trimming() throws {
        var server = FakeTimetableServer(sets: Self.sets())
        let item = try server.createItem(
            in: 2,
            .init(
                title: " Rust ", color: " ", location: "  ", memo: " notes ", times: [Self.cell(1, 540, 630, room: " ")]
            ))
        #expect(item.title == "Rust" && item.color == nil && item.location == nil && item.memo == "notes")
        #expect(item.times[0].value1.location == nil)
    }

    // MARK: - Through the fake server

    @Test("the timetable operations answer over HTTP, and the agenda's classes follow a write")
    func transport() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let client = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        let sets = try await client.listTimetables(.init()).ok.body.json
        #expect(sets.map(\.id) == [3, 1, 2])

        let weekEnd = TimeRules.weekStart(Self.weekStart, offsetBy: 1, in: Self.seoul)
        func classTitles() async throws -> [String] {
            let agenda = try await client.getAgenda(.init(query: .init(from: Self.weekStart, to: weekEnd))).ok.body.json
            return agenda.items.compactMap { item in
                if case ._class(let occurrence) = item { return occurrence.title }
                return nil
            }
        }
        #expect(try await classTitles() == ["Operating systems", "Algorithms", "Networks", "Operating systems"])

        let path = Operations.createTimetableItem.Input.Path(timetableId: 1)
        let created = try await client.createTimetableItem(
            .init(path: path, body: .json(Self.item("Rust workshop", [Self.cell(6, 540, 630)])))
        ).created.body.json
        #expect(created.title == "Rust workshop")
        #expect(try await classTitles().contains("Rust workshop"))

        // The same cell again: a 409 whose details are the cell, as the app reads them.
        let again = try await client.createTimetableItem(
            .init(path: path, body: .json(Self.item("Twice", [Self.cell(6, 540, 630)]))))
        guard case .conflict(let conflict) = again else {
            Issue.record("no 409: \(again)")
            return
        }
        #expect(APIFailure(try conflict.body.json) == .overlap(CellTime(weekday: 6, startMinute: 540, endMinute: 630)))

        let deletion = try await client.deleteTimetableItem(
            .init(path: .init(timetableId: 1, itemId: created.id)))
        guard case .noContent = deletion else {
            Issue.record("no 204: \(deletion)")
            return
        }
        #expect(try await classTitles().contains("Rust workshop") == false)

        // A 400 as the app reads it.
        let refused = try await client.createTimetable(
            .init(body: .json(.init(name: "", valid_from: "2026-01-01", valid_to: "2026-02-01"))))
        guard case .badRequest(let badRequest) = refused else {
            Issue.record("no 400: \(refused)")
            return
        }
        #expect(APIFailure(try badRequest.body.json) == .validation(["name": "must be 1 to 100 characters"]))

        let gone = try await client.deleteTimetable(.init(path: .init(timetableId: 99)))
        guard case .notFound = gone else {
            Issue.record("no 404: \(gone)")
            return
        }
    }

    @Test("each account has its own sets")
    func accounts() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let student = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        let demo = try SampleAgendaTests.client(transport, token: UITestTransport.demoSessionToken)
        _ = try await student.createTimetable(
            .init(body: .json(.init(name: "Student's", valid_from: "2026-10-01", valid_to: "2026-10-31")))
        ).created
        #expect(try await student.listTimetables(.init()).ok.body.json.count == 4)
        #expect(try await demo.listTimetables(.init()).ok.body.json.count == 3)
    }

    @Test("the sample week's conflicts come from the classes: without the class there is none")
    func conflictsFollowTheClasses() throws {
        let full = SampleAgenda.items(weekStart: Self.weekStart, timeZone: Self.seoul)
        let evaluation = try #require(full.first { $0.kind == .evaluation && $0.hasConflict })
        #expect(evaluation.conflicts.map(\.title) == ["Operating systems"])
        #expect(evaluation.conflicts[0].kind == .classOccurrence && evaluation.conflicts[0].id == 1)

        var sets = Self.sets()
        sets[1].items.removeAll { $0.title == "Operating systems" }
        let without = SampleAgenda.week(
            start: Self.weekStart, originHour: 9, timeZone: Self.seoul, variant: .full, timetables: sets
        ).map(AgendaItem.init)
        #expect(without.filter { $0.kind == .classOccurrence }.count == 2)
        #expect(without.filter { $0.kind == .evaluation }.allSatisfy { !$0.hasConflict })
        #expect(without.contains { $0.kind == .slotWindow && $0.hasConflict }, "the event's conflict stays")
    }
}
