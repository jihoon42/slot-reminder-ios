import APIClient
import Foundation

/// When a weekly cell is: the day of the week and wall-clock minutes after local midnight, in the zone the server
/// keeps for the user (data-model.md §4). A cell never runs past midnight.
struct CellTime: Equatable, Hashable, Sendable {
    /// ISO 8601: 1 = Monday … 7 = Sunday.
    var weekday: Int
    /// 0…1439.
    var startMinute: Int
    /// 1…1440; 1440 is the midnight that ends the day.
    var endMinute: Int
}

/// One weekly cell of a class, as the server stores it.
struct TimetableCell: Equatable, Hashable, Sendable, Identifiable {
    let id: Int64
    let time: CellTime
    /// Where this cell takes place when it is not where the class does; nil when the class's location applies.
    let location: String?
}

/// A class (or a shift): what has a title and a colour, and its cells through the week.
struct TimetableItem: Equatable, Hashable, Sendable, Identifiable {
    let id: Int64
    let timetableID: Int64
    let title: String
    /// `#RRGGBB`; nil for the default fill.
    let color: String?
    let location: String?
    let memo: String?
    /// In the server's order: by weekday, then by start.
    let cells: [TimetableCell]
}

/// A timetable set (docs/app-ios.md §4): the classes of one period, as Everytime's "semester timetable" is. Sets may
/// overlap one another in time; the cells of one set may not (data-model.md §3.3).
struct Timetable: Equatable, Hashable, Sendable, Identifiable {
    let id: Int64
    let name: String
    let validFrom: LocalDate
    /// The last day the set applies on.
    let validTo: LocalDate
    /// In the server's order: by id.
    let items: [TimetableItem]

    /// The same set with other classes.
    func with(items: [TimetableItem]) -> Timetable {
        Timetable(id: id, name: name, validFrom: validFrom, validTo: validTo, items: items)
    }
}

/// What `createTimetable` and `updateTimetable` take. The update replaces all three fields.
struct TimetableInput: Equatable, Sendable {
    var name: String
    var validFrom: LocalDate
    var validTo: LocalDate
}

/// What `createTimetableItem` and `replaceTimetableItem` take: always the whole class, with every cell — the server
/// reads a field that is left out as null.
struct TimetableItemInput: Equatable, Sendable {
    var title: String
    var color: String?
    var location: String?
    var memo: String?
    var cells: [TimetableCellInput]
}

struct TimetableCellInput: Equatable, Sendable {
    var time: CellTime
    var location: String?
}

// MARK: - From the generated schemas

/// A timetable the server sent with a `valid_from` or `valid_to` that is not a day.
struct MalformedTimetableDate: Error, Equatable {
    let value: String
}

extension Timetable {
    init(_ schema: Components.Schemas.Timetable) throws {
        guard let validFrom = LocalDate(apiString: schema.valid_from) else {
            throw MalformedTimetableDate(value: schema.valid_from)
        }
        guard let validTo = LocalDate(apiString: schema.valid_to) else {
            throw MalformedTimetableDate(value: schema.valid_to)
        }
        id = schema.id
        name = schema.name
        self.validFrom = validFrom
        self.validTo = validTo
        items = schema.items.map(TimetableItem.init)
    }
}

extension TimetableItem {
    init(_ schema: Components.Schemas.TimetableItem) {
        id = schema.id
        timetableID = schema.timetable_id
        title = schema.title
        color = schema.color
        location = schema.location
        memo = schema.memo
        cells = schema.times.map(TimetableCell.init)
    }
}

extension TimetableCell {
    init(_ schema: Components.Schemas.TimetableCell) {
        id = schema.value2.id
        time = CellTime(
            weekday: schema.value1.weekday, startMinute: schema.value1.start_minute,
            endMinute: schema.value1.end_minute)
        location = schema.value1.location
    }
}

// MARK: - To the generated schemas

extension Components.Schemas.TimetableInput {
    init(_ input: TimetableInput) {
        self.init(name: input.name, valid_from: input.validFrom.apiString, valid_to: input.validTo.apiString)
    }
}

extension Components.Schemas.TimetableItemInput {
    init(_ input: TimetableItemInput) {
        self.init(
            title: input.title, color: input.color, location: input.location, memo: input.memo,
            times: input.cells.map(Components.Schemas.TimetableCellInput.init))
    }
}

extension Components.Schemas.TimetableCellInput {
    init(_ input: TimetableCellInput) {
        self.init(
            weekday: input.time.weekday, start_minute: input.time.startMinute, end_minute: input.time.endMinute,
            location: input.location)
    }
}
