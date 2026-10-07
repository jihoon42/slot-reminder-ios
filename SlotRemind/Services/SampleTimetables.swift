#if DEBUG
    import APIClient
    import Foundation
    import OpenAPIRuntime

    /// The timetable sets behind everything that runs without a server (docs/app-ios.md §9): the `-uiTesting`
    /// server starts with them and expands its agenda's classes from them, so the Timetable tab and the grid show
    /// the same classes and an edit in one is seen in the other.
    ///
    /// Three sets, one for each section of the list: last term's, which is over; this term's, whose classes are the
    /// sample week's; and the next one's. This term's cells hang on the origin hour like the rest of the sample
    /// week (`SampleAgenda`), always on a half hour.
    enum SampleTimetables {
        /// The set in use: its classes are the ones in the sample week.
        static let currentSetID: Int64 = 1

        /// The sets as `listTimetables` orders them: by first day.
        static func sets(now: Date, originHour: Int, timeZone: TimeZone) -> [Components.Schemas.Timetable] {
            let today = LocalDate(now, in: timeZone)
            let month = LocalDate(year: today.year, month: today.month, day: 1)
            let origin = originHour * 60
            // Created a week before the term began; nothing reads these but they are part of the type.
            let stamp = month.adding(months: -1).adding(days: -7).startOfDay(in: timeZone)

            func set(
                _ id: Int64, _ name: String, months: ClosedRange<Int>, _ items: [Components.Schemas.TimetableItem]
            ) -> Components.Schemas.Timetable {
                Components.Schemas.Timetable(
                    id: id, name: name, valid_from: month.adding(months: months.lowerBound).apiString,
                    valid_to: month.adding(months: months.upperBound + 1).adding(days: -1).apiString,
                    items: items, created_at: stamp, updated_at: stamp)
            }
            func item(
                _ id: Int64, in timetable: Int64, _ title: String, color: String?, room: String? = nil,
                memo: String? = nil, _ cells: [(weekday: Int, from: Int, to: Int, room: String?)]
            ) -> Components.Schemas.TimetableItem {
                Components.Schemas.TimetableItem(
                    id: id, timetable_id: timetable, title: title, color: color, location: room, memo: memo,
                    times: cells.enumerated().map { index, cell in
                        Components.Schemas.TimetableCell(
                            value1: .init(
                                weekday: cell.weekday, start_minute: cell.from, end_minute: cell.to,
                                location: cell.room),
                            value2: .init(id: id * 10 + Int64(index)))
                    })
            }

            return [
                set(
                    3, "Spring semester", months: -7 ... -4,
                    [
                        item(
                            31, in: 3, "Calculus", color: "#FBE7A6", room: "C301",
                            [(1, 540, 630, nil), (3, 540, 630, nil)]),
                        // A class whose cells are in different rooms: each cell carries its own.
                        item(
                            32, in: 3, "Physics", color: "#BFE9E4",
                            [(2, 780, 900, "Lab 2"), (4, 780, 840, "C105")]),
                    ]),
                set(
                    currentSetID, "Fall semester", months: -1...2,
                    [
                        item(
                            1, in: currentSetID, "Operating systems", color: "#C9E6F8", room: "B101",
                            memo: "Bring the lab sheet.",
                            [(1, origin + 30, origin + 120, nil), (5, origin + 120, origin + 210, nil)]),
                        item(
                            2, in: currentSetID, "Algorithms", color: nil, room: "A204",
                            [(3, origin + 120, origin + 210, nil)]),
                        item(
                            3, in: currentSetID, "Networks", color: "#C6EBD2", room: "B102",
                            [(4, origin + 30, origin + 150, nil)]),
                    ]),
                set(
                    2, "Winter session", months: 3...4,
                    [
                        item(
                            21, in: 2, "Statistics", color: "#F4D2EE", room: "A101",
                            [(2, 600, 690, nil), (4, 600, 690, nil)])
                    ]),
            ]
        }

        /// The class occurrences of `sets` in `[from, to)`, as the server expands weekly cells (data-model.md §4):
        /// on every day of a set's period that is the cell's day of the week, at the cell's wall-clock minutes in
        /// `timeZone`, with the cell's location or else the class's.
        static func occurrences(
            of sets: [Components.Schemas.Timetable], from: Date, to: Date, timeZone: TimeZone
        ) -> [Components.Schemas.ClassOccurrence] {
            let calendar = TimeRules.calendar(in: timeZone)
            var occurrences: [Components.Schemas.ClassOccurrence] = []
            var day = TimeRules.startOfDay(from, in: timeZone)
            while day < to {
                let date = LocalDate(day, in: timeZone)
                // Gregorian weekdays count from Sunday = 1; ISO from Monday = 1.
                let weekday = (calendar.component(.weekday, from: day) + 5) % 7 + 1
                let nextDay = TimeRules.day(day, offsetBy: 1, in: timeZone)
                func clock(_ minute: Int) -> Date {
                    guard minute < TimeRules.minutesPerDay else { return nextDay }
                    return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: day) ?? day
                }
                for set in sets {
                    guard
                        let first = LocalDate(apiString: set.valid_from), let last = LocalDate(apiString: set.valid_to),
                        first <= date, date <= last
                    else { continue }
                    for item in set.items {
                        for cell in item.times where cell.value1.weekday == weekday {
                            let start = clock(cell.value1.start_minute)
                            let end = clock(cell.value1.end_minute)
                            guard start < to, end > from else { continue }
                            occurrences.append(
                                Components.Schemas.ClassOccurrence(
                                    _type: ._class, item_id: item.id, timetable_id: set.id, title: item.title,
                                    color: item.color, location: cell.value1.location ?? item.location,
                                    starts_at: start, ends_at: end))
                        }
                    }
                }
                day = nextDay
            }
            return occurrences
        }
    }

    /// The timetables of one account on the `-uiTesting` server, kept in memory, with the server's rules
    /// (`timetables.go`, data-model.md §3.3): what a write must look like, and that two cells of one set never
    /// overlap on a day — half-open, so 09:00–10:30 and 10:30–12:00 stand side by side — while sets may overlap
    /// one another.
    struct FakeTimetableServer: Sendable {
        /// Why a write was refused, as the server would answer it.
        enum Rejection: Error, Equatable {
            /// 404.
            case notFound
            /// 400 with these `details`: the field, and the server's words, which the app does not show.
            case validation([String: String])
            /// 409 with the cell that could not be placed.
            case overlap(weekday: Int, startMinute: Int, endMinute: Int)
        }

        typealias Timetable = Components.Schemas.Timetable
        typealias Item = Components.Schemas.TimetableItem
        typealias Cell = Components.Schemas.TimetableCell

        /// In the server's order: by first day, then by id.
        private(set) var sets: [Timetable]
        /// Ids of what is created here, well above the sample's.
        private var nextID: Int64 = 1000

        init(sets: [Timetable]) {
            self.sets = sets
        }

        // MARK: - Sets

        mutating func create(_ input: Components.Schemas.TimetableInput, now: Date) throws -> Timetable {
            let input = try Self.validated(input)
            let set = Timetable(
                id: takeID(), name: input.name, valid_from: input.valid_from, valid_to: input.valid_to, items: [],
                created_at: now, updated_at: now)
            sets.append(set)
            sort()
            return set
        }

        mutating func update(id: Int64, _ input: Components.Schemas.TimetableInput, now: Date) throws -> Timetable {
            let input = try Self.validated(input)
            let index = try index(of: id)
            sets[index].name = input.name
            sets[index].valid_from = input.valid_from
            sets[index].valid_to = input.valid_to
            sets[index].updated_at = now
            let set = sets[index]
            sort()
            return set
        }

        mutating func delete(id: Int64) throws {
            sets.remove(at: try index(of: id))
        }

        // MARK: - Classes

        mutating func createItem(in timetableID: Int64, _ input: Components.Schemas.TimetableItemInput) throws -> Item {
            let input = try Self.validated(input)
            let index = try index(of: timetableID)
            let item = try place(input, as: nextID, firstCellID: nextID + 1, in: sets[index], replacing: nil)
            nextID += 1 + Int64(item.times.count)
            sets[index].items.append(item)
            return item
        }

        mutating func replaceItem(
            id: Int64, in timetableID: Int64, _ input: Components.Schemas.TimetableItemInput
        ) throws -> Item {
            let input = try Self.validated(input)
            let index = try index(of: timetableID)
            guard let position = sets[index].items.firstIndex(where: { $0.id == id }) else {
                throw Rejection.notFound
            }
            // The cells are replaced wholesale: a moved cell never collides with where it was.
            let item = try place(input, as: id, firstCellID: nextID, in: sets[index], replacing: id)
            nextID += Int64(item.times.count)
            sets[index].items[position] = item
            return item
        }

        mutating func deleteItem(id: Int64, in timetableID: Int64) throws {
            let index = try index(of: timetableID)
            guard let position = sets[index].items.firstIndex(where: { $0.id == id }) else {
                throw Rejection.notFound
            }
            sets[index].items.remove(at: position)
        }

        /// The class with its cells in the server's order — by day, then by start — each checked, as it is put in,
        /// against every cell already in the set: the other classes' and the ones of this class before it. The
        /// first that overlaps one is the cell the 409 names.
        private func place(
            _ input: Components.Schemas.TimetableItemInput, as id: Int64, firstCellID: Int64, in set: Timetable,
            replacing replaced: Int64?
        ) throws -> Item {
            var taken = set.items.filter { $0.id != replaced }.flatMap(\.times).map(\.value1)
            var cells: [Cell] = []
            let sorted = input.times.enumerated().sorted { lhs, rhs in
                let left = (lhs.element.weekday, lhs.element.start_minute, lhs.offset)
                let right = (rhs.element.weekday, rhs.element.start_minute, rhs.offset)
                return left < right
            }
            for (offset, cell) in sorted.map(\.element).enumerated() {
                let overlaps = taken.contains { other in
                    other.weekday == cell.weekday && other.start_minute < cell.end_minute
                        && cell.start_minute < other.end_minute
                }
                if overlaps {
                    throw Rejection.overlap(
                        weekday: cell.weekday, startMinute: cell.start_minute, endMinute: cell.end_minute)
                }
                taken.append(cell)
                cells.append(Cell(value1: cell, value2: .init(id: firstCellID + Int64(offset))))
            }
            return Item(
                id: id, timetable_id: set.id, title: input.title, color: input.color, location: input.location,
                memo: input.memo, times: cells)
        }

        // MARK: - Validation

        /// `timetableInput` of the server: a name of 1 to 100 characters once trimmed, two days, the last not
        /// before the first.
        private static func validated(
            _ input: Components.Schemas.TimetableInput
        ) throws -> Components.Schemas.TimetableInput {
            var details: [String: String] = [:]
            let name = input.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || name.unicodeScalars.count > TimetableSetDraft.maxNameLength {
                details["name"] = "must be 1 to 100 characters"
            }
            if let first = LocalDate(apiString: input.valid_from), let last = LocalDate(apiString: input.valid_to) {
                if last < first {
                    details["valid_to"] = "must not be before valid_from"
                }
            } else {
                details["valid_from"] = "valid_from and valid_to are required (YYYY-MM-DD)"
            }
            guard details.isEmpty else { throw Rejection.validation(details) }
            return Components.Schemas.TimetableInput(name: name, valid_from: input.valid_from, valid_to: input.valid_to)
        }

        /// `itemInput` of the server, with its keys: texts are trimmed and an empty one is null; lengths are the
        /// spec's, in characters.
        private static func validated(
            _ input: Components.Schemas.TimetableItemInput
        ) throws -> Components.Schemas.TimetableItemInput {
            var details: [String: String] = [:]
            func bounded(_ text: String?, _ limit: Int, _ key: String) -> String? {
                guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
                    return nil
                }
                if text.unicodeScalars.count > limit {
                    details[key] = "at most \(limit) characters"
                    return nil
                }
                return text
            }

            let title = input.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if title.isEmpty || title.unicodeScalars.count > TimetableItemDraft.maxTitleLength {
                details["title"] = "must be 1 to 200 characters"
            }
            var color = input.color?.trimmingCharacters(in: .whitespacesAndNewlines)
            if color?.isEmpty == true {
                color = nil
            }
            if let hex = color, Token.RGB(hex: hex) == nil {
                details["color"] = "must look like #RRGGBB"
                color = nil
            }
            let location = bounded(input.location, TimetableItemDraft.maxLocationLength, "location")
            let memo = bounded(input.memo, TimetableItemDraft.maxMemoLength, "memo")
            if input.times.isEmpty || input.times.count > TimetableItemDraft.maxCells {
                details["times"] = "must have 1 to 14 cells"
            }
            var cells: [Components.Schemas.TimetableCellInput] = []
            for (index, cell) in input.times.enumerated() {
                if !(1...7).contains(cell.weekday) {
                    details["times[\(index)].weekday"] = "must be 1 (Monday) to 7 (Sunday)"
                } else if !(0...1439).contains(cell.start_minute) || !(1...1440).contains(cell.end_minute) {
                    details["times[\(index)]"] = "start_minute must be 0..1439 and end_minute 1..1440"
                } else if cell.start_minute >= cell.end_minute {
                    details["times[\(index)]"] = "end_minute must be greater than start_minute"
                }
                cells.append(
                    Components.Schemas.TimetableCellInput(
                        weekday: cell.weekday, start_minute: cell.start_minute, end_minute: cell.end_minute,
                        location: bounded(
                            cell.location, TimetableItemDraft.maxLocationLength, "times[\(index)].location")))
            }
            guard details.isEmpty else { throw Rejection.validation(details) }
            return Components.Schemas.TimetableItemInput(
                title: title, color: color, location: location, memo: memo, times: cells)
        }

        // MARK: - Helpers

        private func index(of id: Int64) throws -> Int {
            guard let index = sets.firstIndex(where: { $0.id == id }) else { throw Rejection.notFound }
            return index
        }

        private mutating func takeID() -> Int64 {
            defer { nextID += 1 }
            return nextID
        }

        private mutating func sort() {
            sets.sort { ($0.valid_from, $0.id) < ($1.valid_from, $1.id) }
        }
    }
#endif
