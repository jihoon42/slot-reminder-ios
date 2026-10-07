import Foundation
import Testing

@testable import SlotRemind

/// The class editor's form logic (docs/app-ios.md §4) as tables: minutes and the picker, what is checked before a
/// save, how locations move between the class and its cells, which colour a new class gets, what "Add time" adds.
@Suite("TimetableItemDraft")
struct TimetableItemDraftTests {
    static let set = Timetable(
        id: 12, name: "Fall semester", validFrom: LocalDate(year: 2026, month: 9, day: 1),
        validTo: LocalDate(year: 2026, month: 12, day: 20),
        items: [
            item(31, "Operating systems", color: "#C9E6F8", location: "B101", cells: [(1, 540, 630, nil)]),
            item(32, "Algorithms", color: nil, location: "A204", cells: [(3, 600, 690, nil)]),
        ])

    static func item(
        _ id: Int64, _ title: String, color: String?, location: String?, memo: String? = nil,
        cells: [(Int, Int, Int, String?)]
    ) -> TimetableItem {
        TimetableItem(
            id: id, timetableID: 12, title: title, color: color, location: location, memo: memo,
            cells: cells.enumerated().map { index, cell in
                TimetableCell(
                    id: Int64(index), time: CellTime(weekday: cell.0, startMinute: cell.1, endMinute: cell.2),
                    location: cell.3)
            })
    }

    // MARK: - Minutes and the picker

    @Test(
        "minutes after midnight become the picker's date and come back on the quarter hour",
        arguments: [
            (0, false, 0), (540, false, 540), (1_425, false, 1_425), (0, true, 1_440), (1_440, true, 1_440),
            (630, true, 630),
        ]
    )
    func pickerRoundTrip(minute: Int, isEnd: Bool, expected: Int) {
        let date = QuarterHour.pickerDate(forMinute: minute)
        #expect(QuarterHour.minute(forPickerDate: date, isEnd: isEnd) == expected)
    }

    @Test("the picker's date is the minutes in GMT, with 24:00 shown as 00:00")
    func pickerDate() {
        #expect(QuarterHour.pickerDate(forMinute: 540) == Date(timeIntervalSinceReferenceDate: 540 * 60))
        #expect(QuarterHour.pickerDate(forMinute: 1_440) == Date(timeIntervalSinceReferenceDate: 0))
        let calendar = TimeRules.calendar(in: .gmt)
        let components = calendar.dateComponents([.hour, .minute], from: QuarterHour.pickerDate(forMinute: 630))
        #expect(components.hour == 10 && components.minute == 30)
    }

    @Test(
        "a time off the quarter hour snaps down; seconds and days are dropped",
        arguments: [
            (550.0, false, 540), (559.9, false, 555), (560.0, false, 555), (1_439.0, false, 1_425),
            (10.0, true, 1_440), (-15.0, false, 1_425), (1_515.0, false, 75),
        ]
    )
    func snapping(minutes: Double, isEnd: Bool, expected: Int) {
        let date = Date(timeIntervalSinceReferenceDate: minutes * 60)
        #expect(QuarterHour.minute(forPickerDate: date, isEnd: isEnd) == expected)
    }

    // MARK: - New and existing classes

    @Test("a new class has one Monday morning cell and the first colour the set does not use")
    func newClass() {
        let draft = TimetableItemDraft(newIn: Self.set)
        #expect(draft.title.isEmpty && draft.memo.isEmpty)
        #expect(draft.cells.map(\.time) == [TimetableItemDraft.firstCell])
        #expect(draft.cells[0].location.isEmpty)
        #expect(draft.color == .palette(0), "rose: the set uses sky and no colour")
        #expect(draft.input.color == Token.palette[0].hex)
    }

    static let wholePalette: [String?] = Token.palette.map(\.hex)
    static let nextColorCases: [([String?], Int)] = [
        ([], 0),
        (["#FBD5DC"], 1),
        (["#fbd5dc", "#FFDCC2", nil, "#123456"], 2),
        (wholePalette, 0),
        (Array(wholePalette.dropLast()), 7),
    ]

    @Test(
        "the next default colour is the first unused one, whatever the case of the used hexes, or the first",
        arguments: nextColorCases
    )
    func nextColor(used: [String?], expected: Int) {
        #expect(TimetableItemDraft.nextPaletteIndex(used: used) == expected)
    }

    @Test("an existing class fills the form, each cell showing the class's location when it has none of its own")
    func existingClass() {
        let item = Self.item(
            31, "Operating systems", color: "#c9e6f8", location: "B101", memo: "Lab sheet",
            cells: [(1, 540, 630, nil), (3, 540, 630, "B102")])
        let draft = TimetableItemDraft(item)
        #expect(draft.title == "Operating systems")
        #expect(draft.memo == "Lab sheet")
        #expect(draft.color == .palette(6), "the stored hex in lower case is still the sky palette entry")
        #expect(draft.cells.map(\.location) == ["B101", "B102"])
        #expect(draft.cells.map(\.id) == [0, 1])
        #expect(!draft.differs(from: TimetableItemDraft(item)))
    }

    @Test("a colour outside the palette is kept and sent back as it came, unless the user picks another")
    func foreignColor() {
        let item = Self.item(1, "x", color: "#123456", location: nil, cells: [(1, 540, 630, nil)])
        var draft = TimetableItemDraft(item)
        #expect(draft.color == .other("#123456"))
        #expect(draft.input.color == "#123456")
        draft.color = .palette(3)
        #expect(draft.input.color == "#E1EFB5")
        draft.color = .standard
        #expect(draft.input.color == nil)
        #expect(TimetableItemDraft.ColorChoice.palette(99).hex == nil, "an index the palette does not have")
    }

    // MARK: - Cells

    static let nextCellCases: [(CellTime?, CellTime)] = [
        (nil, CellTime(weekday: 1, startMinute: 540, endMinute: 630)),
        (
            CellTime(weekday: 3, startMinute: 600, endMinute: 690),
            CellTime(weekday: 4, startMinute: 600, endMinute: 690)
        ),
        (
            CellTime(weekday: 7, startMinute: 0, endMinute: 1_440),
            CellTime(weekday: 1, startMinute: 0, endMinute: 1_440)
        ),
    ]

    @Test(
        "the next cell is the last one a day later, Sunday wrapping to Monday; the first cell when there is none",
        arguments: nextCellCases
    )
    func nextCell(last: CellTime?, expected: CellTime) {
        #expect(TimetableItemDraft.cell(after: last) == expected)
    }

    @Test("cells are added up to fourteen, with the last one's location, and removed down to one")
    func addingAndRemoving() {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.cells[0].location = "B101"
        #expect(!draft.canRemoveCell)
        draft.removeCell(id: 0)
        #expect(draft.cells.count == 1, "the only cell stays")

        for _ in 0..<20 {
            draft.addCell()
        }
        #expect(draft.cells.count == TimetableItemDraft.maxCells)
        #expect(!draft.canAddCell)
        #expect(Set(draft.cells.map(\.id)).count == draft.cells.count, "ids stay unique")
        #expect(draft.cells[1].time.weekday == 2 && draft.cells[1].location == "B101")
        #expect(draft.cells[7].time.weekday == 1, "a week later it is Monday again")

        let removed = draft.cells[3].id
        draft.removeCell(id: removed)
        #expect(draft.cells.count == 13)
        #expect(!draft.cells.contains { $0.id == removed })
        #expect(draft.canAddCell)
        draft.addCell()
        #expect(draft.cells.last?.id == 14, "a new id, not a reused one")
    }

    // MARK: - What is sent

    @Test("a location every cell shares is the class's; different ones stay on the cells; blanks are nil")
    func locations() {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.title = "Networks"
        draft.addCell()
        draft.cells[0].location = " B102 "
        draft.cells[1].location = "B102"
        var input = draft.input
        #expect(input.location == "B102")
        #expect(input.cells.map(\.location) == [nil, nil])

        draft.cells[1].location = "Lab 2"
        input = draft.input
        #expect(input.location == nil)
        #expect(input.cells.map(\.location) == ["B102", "Lab 2"])

        draft.cells[1].location = "  "
        input = draft.input
        #expect(input.location == nil, "one has a room and one has none: they differ")
        #expect(input.cells.map(\.location) == ["B102", nil])

        draft.cells[0].location = ""
        input = draft.input
        #expect(input.location == nil && input.cells.map(\.location) == [nil, nil])
    }

    @Test("the input is trimmed as the server trims, and empty texts are left out")
    func trimming() {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.title = "\u{3000} Networks \n"
        draft.memo = " \t"
        let input = draft.input
        #expect(input.title == "Networks")
        #expect(input.memo == nil)
        #expect(input.cells.map(\.time) == draft.cells.map(\.time))
        draft.memo = " Bring cables "
        #expect(draft.input.memo == "Bring cables")
    }

    @Test("what was opened is not a change; what differs from it is")
    func changes() {
        let original = TimetableItemDraft(Self.set.items[0])
        var draft = original
        #expect(!draft.differs(from: original))
        draft.title += " "
        #expect(draft.differs(from: original))
        draft = original
        draft.cells[0].time.endMinute += 15
        #expect(draft.differs(from: original))
        draft = original
        draft.addCell()
        draft.removeCell(id: draft.cells[1].id)
        #expect(!draft.differs(from: original), "a cell added and taken away again is no change")
    }

    // MARK: - Checked before sending

    @Test("a complete class passes")
    func valid() {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.title = "Networks"
        #expect(draft.localErrors.isEmpty)
        #expect(draft.localErrors == ItemFormErrors())
    }

    static let latin200 = String(repeating: "a", count: 200)
    /// 600 bytes, 200 scalars.
    static let hangul200 = String(repeating: "한", count: 200)
    /// 100 characters, 200 scalars.
    static let flags100 = String(repeating: "🇰🇷", count: 100)
    static let titleCases: [(String, FormIssue?)] = [
        ("", .titleMissing),
        ("   \n", .titleMissing),
        (latin200, nil),
        (" \(latin200) ", nil),
        ("\(latin200)a", .titleTooLong),
        (hangul200, nil),
        ("\(hangul200)한", .titleTooLong),
        (flags100, nil),
        ("\(flags100)🇰🇷", .titleTooLong),
    ]

    @Test(
        "the title is required and bounded, the bound counted in Unicode scalars of the trimmed text",
        arguments: titleCases
    )
    func titleRules(title: String, expected: FormIssue?) {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.title = title
        #expect(draft.localErrors.title == expected)
    }

    @Test("notes and locations are bounded the same way")
    func lengthRules() {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.title = "x"
        draft.memo = String(repeating: "메", count: 2_000)
        draft.cells[0].location = String(repeating: "장", count: 200)
        #expect(draft.localErrors.isEmpty)
        draft.memo += "모"
        draft.cells[0].location += "소"
        let errors = draft.localErrors
        #expect(errors.memo == .memoTooLong)
        #expect(errors.cells == [0: [.locationTooLong]])
    }

    @Test(
        "a cell ends after it starts",
        arguments: [
            (540, 630, false), (0, 1_440, false), (1_425, 1_440, false), (600, 600, true), (630, 540, true),
        ]
    )
    func cellOrder(start: Int, end: Int, isWrong: Bool) {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.title = "x"
        draft.cells[0].time = CellTime(weekday: 1, startMinute: start, endMinute: end)
        #expect(draft.localErrors.cells[0] == (isWrong ? [.endNotAfterStart] : nil))
    }

    @Test("several things wrong are all said, each in its place")
    func everything() {
        var draft = TimetableItemDraft(newIn: Self.set)
        draft.addCell()
        draft.cells[1].time.endMinute = draft.cells[1].time.startMinute
        draft.cells[1].location = String(repeating: "x", count: 201)
        let errors = draft.localErrors
        #expect(errors.title == .titleMissing)
        #expect(errors.cells == [1: [.endNotAfterStart, .locationTooLong]])
        #expect(errors.times == nil)
        #expect(errors.general.isEmpty)
        #expect(errors.firstPlace(in: draft) == .title)
    }

    // MARK: - The set's sheet

    @Test("a new set runs from today for four months and is checked like a class")
    func setDraft() {
        let today = LocalDate(year: 2026, month: 10, day: 31)
        var draft = TimetableSetDraft(newFrom: today)
        #expect(draft.validFrom == today)
        #expect(draft.validTo == LocalDate(year: 2027, month: 2, day: 28))
        #expect(draft.localErrors.name == .nameMissing)
        draft.name = " Part-time job "
        #expect(draft.localErrors.isEmpty)
        #expect(draft.input == TimetableInput(name: "Part-time job", validFrom: today, validTo: draft.validTo))
        draft.name = String(repeating: "한", count: 101)
        #expect(draft.localErrors.name == .nameTooLong)
        draft.name = "x"
        draft.validTo = today
        #expect(draft.localErrors.isEmpty, "a set may end on the day it starts")
        draft.validTo = today.adding(days: -1)
        #expect(draft.localErrors.period == .periodReversed)
        #expect(TimetableSetDraft(Self.set).name == "Fall semester")
    }
}
