import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The generated timetable schemas → `Model` (docs/app-ios.md §6) against the fixture, which leaves nullable keys
/// out as the server does and writes one explicit null; and the inputs the other way.
@Suite("Timetable model")
struct TimetableModelTests {
    static func decodeSets(_ fixture: String = "timetables") throws -> [Timetable] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try LenientISO8601DateTranscoder().decode(text)
        }
        let schemas = try decoder.decode([Components.Schemas.Timetable].self, from: Fixtures.data(fixture))
        return try schemas.map(Timetable.init)
    }

    @Test("decodes the sets with their days as days, in the server's order")
    func sets() throws {
        let sets = try Self.decodeSets()
        #expect(sets.map(\.id) == [7, 12])
        #expect(sets[0].name == "Spring semester")
        #expect(sets[0].validFrom == LocalDate(year: 2026, month: 3, day: 2))
        #expect(sets[0].validTo == LocalDate(year: 2026, month: 6, day: 19))
        #expect(sets[0].items.isEmpty)
        #expect(sets[1].validFrom == LocalDate(year: 2026, month: 9, day: 1))
        #expect(sets[1].validTo == LocalDate(year: 2026, month: 12, day: 20))
        #expect(sets[1].items.map(\.id) == [31, 32])
    }

    @Test("keeps the class fields, with a key left out and an explicit null both nil")
    func items() throws {
        let items = try Self.decodeSets()[1].items
        let os = items[0]
        #expect(os.timetableID == 12)
        #expect(os.title == "운영체제")
        #expect(os.color == "#C9E6F8")
        #expect(os.location == "B101")
        #expect(os.memo == nil, "key absent → nil")
        #expect(os.cells.map(\.id) == [301, 302])
        #expect(os.cells[0].time == CellTime(weekday: 1, startMinute: 540, endMinute: 630))
        #expect(os.cells[0].location == nil, "the class's location applies")
        #expect(os.cells[1].location == "B102", "this cell's own")

        let algorithms = items[1]
        #expect(algorithms.color == nil, "explicit null → nil")
        #expect(algorithms.location == nil)
        #expect(algorithms.memo == "Chapters 1–4 first.")
        #expect(algorithms.cells.count == 1)
        #expect(algorithms.cells[0].location == nil, "explicit null → nil")
    }

    @Test("a set whose day is not a day is refused rather than moved")
    func malformedDate() throws {
        let schema = Components.Schemas.Timetable(
            id: 1, name: "x", valid_from: "2026-02-30", valid_to: "2026-06-01", items: [], created_at: Date(),
            updated_at: Date())
        #expect(throws: MalformedTimetableDate(value: "2026-02-30")) {
            try Timetable(schema)
        }
    }

    @Test("a set input writes its days in the wire format")
    func setInput() {
        let input = TimetableInput(
            name: "Fall", validFrom: LocalDate(year: 2026, month: 9, day: 1),
            validTo: LocalDate(year: 2026, month: 12, day: 31))
        let schema = Components.Schemas.TimetableInput(input)
        #expect(schema.name == "Fall")
        #expect(schema.valid_from == "2026-09-01")
        #expect(schema.valid_to == "2026-12-31")
    }

    @Test("a class input carries every cell and leaves nil fields out of the JSON")
    func itemInput() throws {
        let input = TimetableItemInput(
            title: "Networks", color: nil, location: "B102", memo: nil,
            cells: [
                TimetableCellInput(time: CellTime(weekday: 4, startMinute: 570, endMinute: 690), location: nil),
                TimetableCellInput(time: CellTime(weekday: 6, startMinute: 0, endMinute: 1440), location: "Lab"),
            ])
        let schema = Components.Schemas.TimetableItemInput(input)
        #expect(schema.times.count == 2)
        #expect(schema.times[1].weekday == 6)
        #expect(schema.times[1].start_minute == 0)
        #expect(schema.times[1].end_minute == 1440)
        #expect(schema.times[1].location == "Lab")

        let data = try JSONEncoder().encode(schema)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["title", "location", "times"], "nil is left out, not written as null")
        let times = try #require(object["times"] as? [[String: Any]])
        #expect(Set(times[0].keys) == ["weekday", "start_minute", "end_minute"])
    }

    @Test("a set can be given other classes")
    func withItems() throws {
        let set = try Self.decodeSets()[1]
        let fewer = set.with(items: Array(set.items.prefix(1)))
        #expect(fewer.id == set.id && fewer.name == set.name && fewer.validTo == set.validTo)
        #expect(fewer.items.map(\.id) == [31])
    }
}
