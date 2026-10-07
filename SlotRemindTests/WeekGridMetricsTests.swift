import CoreGraphics
import Foundation
import Testing

@testable import SlotRemind

/// The drawing rules of docs/design.md §4.2, §4.3 and §5 as tables: where a block goes, how many lines it holds,
/// how tall it is to the finger, what the all-day strip shows and where the grid first scrolls to.
@Suite("WeekGridMetrics")
struct WeekGridMetricsTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// iPhone SE and 12 mini, the default axis 08:00–22:00.
    static let narrow = WeekGridMetrics(width: 375, axisStart: 480, axisEnd: 1320)
    /// `(375 − 34) / 7`.
    static let narrowColumn: CGFloat = 341.0 / 7

    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        let components = DateComponents(year: 2026, month: 10, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: seoul).date(from: components) ?? .distantPast
    }

    /// An event on a day of October 2026: 10:00–11:00, or the whole day.
    static func event(_ id: Int64, allDay: Bool = false, day: Int = 9) -> AgendaItem {
        let start = allDay ? at(day, 0) : at(day, 10)
        let end = allDay ? at(day + 1, 0) : at(day, 11)
        return .event(
            PersonalEvent(
                id: id, title: "Event \(id)", startsAt: start, endsAt: end, isAllDay: allDay, location: nil, memo: nil,
                color: nil)
        )
    }

    static func block(
        lane: Int = 0, laneCount: Int = 1, overlay: Bool = false, day: Int = 0, start: Int = 540, end: Int = 600
    ) -> WeekLayout.Block {
        WeekLayout.Block(
            id: "test#\(day)", item: event(1), dayIndex: day, yStart: start, yEnd: end, lane: lane,
            laneCount: laneCount, isOverlay: overlay, hasConflict: overlay, continues: false, isContinuation: false)
    }

    static func isClose(_ lhs: CGFloat, _ rhs: CGFloat) -> Bool {
        abs(lhs - rhs) < 0.001
    }

    // MARK: - Columns and the axis

    @Test("seven columns share the width left of the 34 pt time axis")
    func columns() {
        let metrics = Self.narrow
        #expect(Self.isClose(metrics.columnWidth, Self.narrowColumn))
        #expect(Self.isClose(metrics.columnsWidth, 341))
        #expect(metrics.columnX(0) == 0)
        #expect(Self.isClose(metrics.columnX(6), 6 * Self.narrowColumn))
        #expect(WeekGridMetrics(width: 20, axisStart: 480, axisEnd: 1320).columnWidth == 0, "never negative")
    }

    @Test(
        "one minute is one point down the axis, after the top margin",
        arguments: [
            (480, 480, 8.0), (480, 540, 68.0), (480, 1320, 848.0), (360, 480, 128.0), (0, 0, 8.0), (0, 1440, 1448.0),
        ]
    )
    func minuteToPoint(axisStart: Int, minute: Int, expected: Double) {
        let metrics = WeekGridMetrics(width: 375, axisStart: axisStart, axisEnd: 1440)
        #expect(metrics.y(forMinute: minute) == CGFloat(expected))
    }

    @Test("the content is as tall as the axis plus a margin at each end")
    func contentHeight() {
        #expect(Self.narrow.contentHeight == CGFloat(840 + 2 * 8))
        #expect(WeekGridMetrics(width: 375, axisStart: 360, axisEnd: 1440).contentHeight == CGFloat(1080 + 2 * 8))
    }

    // MARK: - Text

    @Test(
        "a block shows no text under 15 pt, one line under 30 pt, two from 30 pt",
        arguments: [(1.0, 0), (14.0, 0), (15.0, 1), (29.0, 1), (30.0, 2), (45.0, 2), (120.0, 2)]
    )
    func lineCount(height: Double, lines: Int) {
        #expect(WeekGridMetrics.textLineCount(forHeight: CGFloat(height)) == lines)
    }

    @Test(
        "text sits 3 pt from the top, or as far as the lines leave room",
        arguments: [
            (15.0, 1, 1.0), (16.0, 1, 1.5), (19.0, 1, 3.0), (29.0, 1, 3.0), (30.0, 2, 2.0), (32.0, 2, 3.0),
            (60.0, 2, 3.0), (12.0, 1, 0.0),
        ]
    )
    func textTopPadding(height: Double, lines: Int, expected: Double) {
        #expect(WeekGridMetrics.textTopPadding(forHeight: CGFloat(height), lines: lines) == CGFloat(expected))
    }

    @Test("text is cut with an ellipsis unless the block is too narrow for a letter and an ellipsis")
    func textClipping() {
        #expect(!WeekGridMetrics.clipsText(forWidth: Self.narrowColumn - 1), "a whole column")
        #expect(WeekGridMetrics.clipsText(forWidth: (Self.narrowColumn - 1) / 2 - 1), "one of two lanes at 375 pt")
        #expect(!WeekGridMetrics.clipsText(forWidth: 34))
        #expect(WeekGridMetrics.clipsText(forWidth: 33.9))
    }

    // MARK: - Blocks

    @Test("a block that overlaps nothing fills its column up to the 1 pt gap, at the height of its minutes")
    func loneBlock() {
        let frame = Self.narrow.frame(for: Self.block(day: 2, start: 570, end: 615))
        #expect(Self.isClose(frame.minX, 2 * Self.narrowColumn))
        #expect(Self.isClose(frame.width, Self.narrowColumn - 1))
        #expect(frame.minY == 98)
        #expect(frame.height == 45)
    }

    @Test("a 42 item sits 2 pt inside its column on both sides, and only there")
    func overlayInset() {
        let frame = Self.narrow.frame(for: Self.block(overlay: true, day: 1, start: 540, end: 570))
        #expect(Self.isClose(frame.minX, Self.narrowColumn + 2))
        #expect(Self.isClose(frame.width, Self.narrowColumn - 1 - 4))
        #expect(frame.minY == 68, "the top is the start time, not inset")
        #expect(frame.height == 30, "the height is the length, not inset")
    }

    @Test("two lanes share a 375 pt screen's column: 24 pt each is still more than 20")
    func twoLanes() {
        let metrics = Self.narrow
        #expect(metrics.splitsLanes(2))
        let laneWidth = (Self.narrowColumn - 1) / 2
        let first = metrics.frame(for: Self.block(lane: 0, laneCount: 2))
        let second = metrics.frame(for: Self.block(lane: 1, laneCount: 2))
        #expect(first.minX == 0)
        #expect(Self.isClose(first.width, laneWidth - 1), "a 1 pt gap before the next lane")
        #expect(Self.isClose(second.minX, laneWidth))
        #expect(Self.isClose(second.width, laneWidth), "the last lane ends where a lone block would")
        #expect(Self.isClose(second.maxX, Self.narrowColumn - 1))
    }

    @Test("three lanes would be 16 pt each: the lanes are ignored and the blocks cascade, 2 pt further in per lane")
    func cascade() {
        let metrics = Self.narrow
        #expect(!metrics.splitsLanes(3))
        let usable = Self.narrowColumn - 1
        for lane in 0..<3 {
            let frame = metrics.frame(for: Self.block(lane: lane, laneCount: 3))
            #expect(Self.isClose(frame.minX, CGFloat(lane) * 2), "lane \(lane)")
            #expect(Self.isClose(frame.width, usable - CGFloat(lane) * 4), "lane \(lane)")
        }
        let deep = metrics.frame(for: Self.block(lane: 30, laneCount: 31))
        #expect(Self.isClose(deep.width, 20), "a cascade never narrows a block below the minimum lane width")
        #expect(Self.isClose(deep.midX, usable / 2))
    }

    @Test(
        "lanes split exactly while each keeps 20 pt",
        arguments: [
            (321.0, 2, true), (320.0, 2, false), (375.0, 2, true), (375.0, 3, false), (440.0, 3, false),
            (462.0, 3, true),
        ]
    )
    func laneThreshold(width: Double, laneCount: Int, splits: Bool) {
        #expect(WeekGridMetrics(width: CGFloat(width), axisStart: 480, axisEnd: 1320).splitsLanes(laneCount) == splits)
    }

    @Test("one lane is never a split")
    func singleLane() {
        #expect(!Self.narrow.splitsLanes(1))
        #expect(!Self.narrow.splitsLanes(0))
    }

    @Test("later lanes are drawn over earlier ones and 42 items over all of them")
    func drawingOrder() {
        let low = WeekGridMetrics.zIndex(for: Self.block(lane: 0, laneCount: 3))
        let high = WeekGridMetrics.zIndex(for: Self.block(lane: 2, laneCount: 3))
        let overlay = WeekGridMetrics.zIndex(for: Self.block(overlay: true))
        #expect(low < high)
        #expect(high < overlay)
        #expect(WeekGridMetrics.zIndex(for: Self.block(lane: 99, laneCount: 100)) < overlay)
    }

    @Test(
        "a block is at least 44 pt tall to the finger, centred on what is drawn",
        arguments: [(15.0, 44.0), (30.0, 44.0), (44.0, 44.0), (60.0, 60.0), (1.0, 44.0)]
    )
    func tapFrame(height: Double, expected: Double) {
        let frame = CGRect(x: 10, y: 100, width: 40, height: CGFloat(height))
        let target = WeekGridMetrics.tapFrame(for: frame)
        #expect(target.height == CGFloat(expected))
        #expect(target.midY == frame.midY)
        #expect(target.minX == frame.minX)
        #expect(target.width == frame.width)
    }

    @Test("the conflict badge sticks out 4 pt, less in Sunday's column so that it stays on the screen")
    func badgeOverhang() {
        let metrics = Self.narrow
        let monday = metrics.frame(for: Self.block(overlay: true, day: 0))
        let sunday = metrics.frame(for: Self.block(overlay: true, day: 6))
        #expect(metrics.conflictBadgeOverhang(for: monday) == 4)
        #expect(Self.isClose(metrics.conflictBadgeOverhang(for: sunday), 3), "the gap and the inset are all there is")
        #expect(sunday.maxX + metrics.conflictBadgeOverhang(for: sunday) <= metrics.columnsWidth + 0.001)
    }

    // MARK: - The all-day strip

    @Test("a day shows up to two all-day events; from the third, the first and +n", arguments: [0, 1, 2, 3, 5])
    func allDayCells(count: Int) {
        let items = (0..<count).map { Self.event(Int64($0), allDay: true) }
        let cells = WeekGridMetrics.allDayCells(for: items)
        switch count {
        case 0...2:
            #expect(cells == items.map(WeekGridMetrics.AllDayCell.item))
        default:
            #expect(cells == [.item(items[0]), .more(count - 1)])
        }
        #expect(cells.count <= WeekGridMetrics.maximumAllDayRows)
        #expect(Set(cells.map(\.id)).count == cells.count, "cells are identifiable")
    }

    @Test("the strip is as tall as its busiest day needs, two rows at most, and absent without all-day events")
    func allDayRows() {
        let week = Self.at(5, 0)
        func rows(_ items: [AgendaItem]) -> Int {
            WeekGridMetrics.allDayRowCount(in: WeekLayout(items: items, weekStart: week, timeZone: Self.seoul))
        }
        #expect(rows([]) == 0)
        #expect(rows([Self.event(1)]) == 0, "a timed event is not in the strip")
        #expect(rows([Self.event(1, allDay: true)]) == 1)
        #expect(rows([Self.event(1, allDay: true), Self.event(2, allDay: true, day: 10)]) == 1, "on different days")
        #expect(rows([Self.event(1, allDay: true), Self.event(2, allDay: true)]) == 2)
        #expect(rows((1...4).map { Self.event($0, allDay: true) }) == 2)
    }

    // MARK: - Now and the first scroll position

    @Test("today is the column now falls in, and now is its wall-clock minute; another week has neither")
    func today() {
        let layout = WeekLayout(items: [], weekStart: Self.at(5, 0), timeZone: Self.seoul)
        #expect(WeekGridMetrics.todayIndex(in: layout, now: Self.at(7, 10, 30)) == 2)
        #expect(WeekGridMetrics.nowMinute(in: layout, now: Self.at(7, 10, 30)) == 630)
        #expect(WeekGridMetrics.todayIndex(in: layout, now: Self.at(5, 0)) == 0, "Monday 00:00 is this week")
        #expect(WeekGridMetrics.todayIndex(in: layout, now: Self.at(11, 23, 59)) == 6)
        #expect(WeekGridMetrics.todayIndex(in: layout, now: Self.at(12, 0)) == nil, "the next Monday is not")
        #expect(WeekGridMetrics.nowMinute(in: layout, now: Self.at(12, 0)) == nil)
        #expect(WeekGridMetrics.todayIndex(in: layout, now: Self.at(4, 23, 59)) == nil)
    }

    @Test(
        "the current-time line is drawn only while now is on the axis",
        arguments: [(479, false), (480, true), (900, true), (1320, true), (1321, false)]
    )
    func nowLine(minute: Int, shown: Bool) {
        #expect(Self.narrow.showsNowLine(atMinute: minute) == shown)
    }

    @Test(
        "the grid first shows 08:00, or an hour before now when today is in the week and now is on the axis",
        arguments: [
            (480, 1320, nil, 480),  // another week
            (480, 1320, 630, 570),  // 10:30 → 09:30
            (480, 1320, 500, 480),  // 08:20 → not above the axis
            (480, 1320, 479, 480),  // before the axis
            (480, 1320, 1319, 1259),  // 21:59 → 20:59
            (480, 1320, 1320, 480),  // the end of the axis is no longer on it
            (480, 1320, 1400, 480),  // late evening
            (360, 1440, nil, 480),  // a longer axis still opens at 08:00
            (360, 1440, 400, 360),  // 06:40 on an axis from 06:00
            (360, 1440, 1430, 1370),
            (0, 1440, 30, 0),
        ] as [(Int, Int, Int?, Int)]
    )
    func firstScroll(axisStart: Int, axisEnd: Int, nowMinute: Int?, expected: Int) {
        let metrics = WeekGridMetrics(width: 375, axisStart: axisStart, axisEnd: axisEnd)
        #expect(metrics.firstScrollMinute(nowMinute: nowMinute) == expected)
    }

    @Test("scrolling to a minute leaves the margin above it in view")
    func scrollOffset() {
        #expect(Self.narrow.scrollOffset(forMinute: 480) == 0)
        #expect(Self.narrow.scrollOffset(forMinute: 570) == 90)
        #expect(Self.narrow.scrollOffset(forMinute: 100) == 0, "never above the content")
        let leftAbove = Self.narrow.y(forMinute: 570) - Self.narrow.scrollOffset(forMinute: 570)
        #expect(leftAbove == WeekGridMetrics.verticalMargin)
    }

    // MARK: - A pressed spot

    /// Points of the columns area at 375 pt: x from Monday's leading edge (a column is 48.71 pt), y from the top
    /// of the content (the axis begins 8 pt down).
    static let slotCases: [(x: Double, y: Double, day: Int?, minute: Int?)] = [
        (0, 8, 0, 480),  // the top-left corner: Monday 08:00
        (0, 7.9, nil, nil),  // the margin above the axis
        (293.3, 98.5, 6, 570),  // Sunday 09:30, the half minute dropped
        (293.3, 108, 6, 570),  // 09:40 is the quarter hour before
        (-5, 22.9, 0, 480),  // left of Monday is Monday; 08:14 is 08:00
        (1_000, 847, 6, 1_305),  // right of Sunday is Sunday; the last minute of the axis is 21:45
        (100, 848, nil, nil),  // the end of the axis is no longer on it
        (100, 2_000, nil, nil),
    ]

    @Test("a point of the columns is a column and the quarter hour before its minute", arguments: slotCases)
    func slot(x: Double, y: Double, day: Int?, minute: Int?) {
        let slot = Self.narrow.slot(at: CGPoint(x: x, y: y))
        #expect(slot?.dayIndex == day)
        #expect(slot?.minute == minute)
        #expect(WeekGridMetrics(width: 20, axisStart: 480, axisEnd: 1320).slot(at: CGPoint(x: x, y: y)) == nil)
    }

    @Test("the placeholder fills its column for an hour from the slot, and stops where the axis ends")
    func placeholderFrame() {
        let metrics = Self.narrow
        let sunday = metrics.placeholderFrame(for: GridSlot(dayIndex: 6, minute: 570))
        #expect(Self.isClose(sunday.minX, 6 * Self.narrowColumn))
        #expect(sunday.minY == CGFloat(98), "8 pt of margin and 90 minutes")
        #expect(Self.isClose(sunday.width, Self.narrowColumn - 1))
        #expect(sunday.height == CGFloat(60))
        let late = metrics.placeholderFrame(for: GridSlot(dayIndex: 0, minute: 1_290))
        #expect(late.height == CGFloat(30), "21:30 to the end of the axis at 22:00")
        #expect(metrics.placeholderFrame(for: GridSlot(dayIndex: 0, minute: 1_320)).height == 0)
    }
}
