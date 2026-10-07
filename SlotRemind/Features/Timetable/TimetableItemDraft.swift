import Foundation

/// The quarter hours a cell's times move in, and how minutes after midnight become what a time picker holds.
///
/// The picker runs in GMT from the reference date, so its date is nothing but the minutes: no zone and no clock
/// change of the device can move a cell.
enum QuarterHour {
    static let step = 15

    /// The date a time picker shows for `minute`. 24:00, the end of the day, shows as 00:00.
    static func pickerDate(forMinute minute: Int) -> Date {
        Date(timeIntervalSinceReferenceDate: TimeInterval(minute % TimeRules.minutesPerDay) * 60)
    }

    /// The minutes of what a time picker shows, on the quarter hour at or before it. An end at 00:00 is the
    /// midnight that ends the day, 24:00.
    static func minute(forPickerDate date: Date, isEnd: Bool) -> Int {
        let minutes = Int((date.timeIntervalSinceReferenceDate / 60).rounded(.down))
        let ofDay = (minutes % TimeRules.minutesPerDay + TimeRules.minutesPerDay) % TimeRules.minutesPerDay
        let snapped = ofDay - ofDay % step
        return isEnd && snapped == 0 ? TimeRules.minutesPerDay : snapped
    }
}

/// A class while the editor has it (docs/app-ios.md §4): what the fields hold as they are typed, the cells with a
/// location each, and what all of it comes to when it is sent.
struct TimetableItemDraft: Equatable, Sendable {
    static let maxCells = 14
    /// The spec's `maxLength` values: counted in Unicode scalars, as JSON Schema counts, on the trimmed text.
    static let maxTitleLength = 200
    static let maxLocationLength = 200
    static let maxMemoLength = 2000
    /// Monday 09:00–10:30: the cell a new class starts with.
    static let firstCell = CellTime(weekday: 1, startMinute: 540, endMinute: 630)

    /// The colour row's choice.
    enum ColorChoice: Equatable, Sendable {
        /// No colour: the default fill.
        case standard
        /// `Token.palette[index]`.
        case palette(Int)
        /// A `#RRGGBB` that is not in the palette — another client stored it. Sent back as it came unless the
        /// user picks something else.
        case other(String)

        init(hex: String?) {
            guard let hex else {
                self = .standard
                return
            }
            self = Token.paletteIndex(hex: hex).map(ColorChoice.palette) ?? .other(hex)
        }

        /// What the server stores: the palette's light value (docs/design.md §4.1).
        var hex: String? {
            switch self {
            case .standard: nil
            case .palette(let index): Token.palette.indices.contains(index) ? Token.palette[index].hex : nil
            case .other(let hex): hex
            }
        }
    }

    struct Cell: Equatable, Identifiable, Sendable {
        /// The cell's identity while the editor is open; not the server's id.
        let id: Int
        var time: CellTime
        /// What the field holds; empty for no location.
        var location: String
    }

    var title: String
    var memo: String
    var color: ColorChoice
    var cells: [Cell]
    private var nextCellID: Int

    /// A new class in `set`: one cell on Monday morning and the first palette colour the set does not use yet.
    init(newIn set: Timetable) {
        title = ""
        memo = ""
        color = .palette(Self.nextPaletteIndex(used: set.items.map(\.color)))
        cells = [Cell(id: 0, time: Self.firstCell, location: "")]
        nextCellID = 1
    }

    /// A class as the server has it. A cell without a location of its own shows the class's.
    init(_ item: TimetableItem) {
        title = item.title
        memo = item.memo ?? ""
        color = ColorChoice(hex: item.color)
        cells = item.cells.enumerated().map { index, cell in
            Cell(id: index, time: cell.time, location: cell.location ?? item.location ?? "")
        }
        nextCellID = item.cells.count
    }

    /// The first palette colour none of `used` is, whatever the case of their digits; the first one when the
    /// palette is used up.
    static func nextPaletteIndex(used: [String?]) -> Int {
        let taken = Set(used.compactMap { $0.flatMap(Token.paletteIndex(hex:)) })
        return Token.palette.indices.first { !taken.contains($0) } ?? 0
    }

    // MARK: - Cells

    var canAddCell: Bool { cells.count < Self.maxCells }
    /// A class keeps at least one cell.
    var canRemoveCell: Bool { cells.count > 1 }

    /// The cell "Add time" appends: the last one, a day later in the week — a class is often at the same hour on
    /// several days. After Sunday comes Monday.
    static func cell(after last: CellTime?) -> CellTime {
        guard let last else { return firstCell }
        return CellTime(weekday: last.weekday % 7 + 1, startMinute: last.startMinute, endMinute: last.endMinute)
    }

    mutating func addCell() {
        guard canAddCell else { return }
        let last = cells.last
        cells.append(Cell(id: nextCellID, time: Self.cell(after: last?.time), location: last?.location ?? ""))
        nextCellID += 1
    }

    mutating func removeCell(id: Int) {
        guard canRemoveCell else { return }
        cells.removeAll { $0.id == id }
    }

    // MARK: - What is sent

    /// Whether the fields hold something else than `other`'s: what "Cancel" would throw away.
    func differs(from other: TimetableItemDraft) -> Bool {
        title != other.title || memo != other.memo || color != other.color
            || cells.map(\.time) != other.cells.map(\.time) || cells.map(\.location) != other.cells.map(\.location)
    }

    /// The class as the server takes it: texts trimmed as the server trims them, an empty one left out. A location
    /// every cell has is the class's and the cells carry none; otherwise each cell carries its own. The cells go
    /// in the order of the form, which is how the server numbers them in a 400.
    var input: TimetableItemInput {
        let locations = cells.map { Self.trimmed($0.location) }
        let isShared = Set(locations).count <= 1
        return TimetableItemInput(
            title: Self.trimmed(title) ?? "",
            color: color.hex,
            location: isShared ? locations.first ?? nil : nil,
            memo: Self.trimmed(memo),
            cells: zip(cells, locations).map { cell, location in
                TimetableCellInput(time: cell.time, location: isShared ? nil : location)
            })
    }

    /// What can be told is wrong before the server is asked: no title, a text longer than the spec allows, no cell
    /// or too many, a cell that does not end after it starts. Overlaps are not looked for here — the rule is the
    /// database's constraint (data-model.md §3.3) and it is not kept in two places.
    var localErrors: ItemFormErrors {
        var errors = ItemFormErrors()
        let title = Self.trimmed(title) ?? ""
        if title.isEmpty {
            errors.title = .titleMissing
        } else if title.unicodeScalars.count > Self.maxTitleLength {
            errors.title = .titleTooLong
        }
        if let memo = Self.trimmed(memo), memo.unicodeScalars.count > Self.maxMemoLength {
            errors.memo = .memoTooLong
        }
        if cells.isEmpty || cells.count > Self.maxCells {
            errors.times = .cellCount
        }
        for cell in cells {
            var issues: [FormIssue] = []
            if cell.time.endMinute <= cell.time.startMinute {
                issues.append(.endNotAfterStart)
            }
            if let location = Self.trimmed(cell.location), location.unicodeScalars.count > Self.maxLocationLength {
                issues.append(.locationTooLong)
            }
            if !issues.isEmpty {
                errors.cells[cell.id] = issues
            }
        }
        return errors
    }

    /// Without the white space around it, as the server's `strings.TrimSpace` leaves it; nil when nothing is left.
    static func trimmed(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// A timetable set while its sheet has it: the name as typed and the two days of its period.
struct TimetableSetDraft: Equatable, Sendable {
    /// The spec's `maxLength`, in Unicode scalars of the trimmed name.
    static let maxNameLength = 100
    /// How long a new set runs: from today to the same day four months on.
    static let defaultMonths = 4

    var name: String
    var validFrom: LocalDate
    var validTo: LocalDate

    /// A new set, from `today`.
    init(newFrom today: LocalDate) {
        name = ""
        validFrom = today
        validTo = today.adding(months: Self.defaultMonths)
    }

    init(_ set: Timetable) {
        name = set.name
        validFrom = set.validFrom
        validTo = set.validTo
    }

    var input: TimetableInput {
        TimetableInput(
            name: TimetableItemDraft.trimmed(name) ?? "", validFrom: validFrom, validTo: validTo)
    }

    /// What can be told is wrong before the server is asked: no name, a name too long, a period that ends before
    /// it starts (it may end on the day it starts).
    var localErrors: SetFormErrors {
        var errors = SetFormErrors()
        let name = TimetableItemDraft.trimmed(name) ?? ""
        if name.isEmpty {
            errors.name = .nameMissing
        } else if name.unicodeScalars.count > Self.maxNameLength {
            errors.name = .nameTooLong
        }
        if validTo < validFrom {
            errors.period = .periodReversed
        }
        return errors
    }
}
