import CoreGraphics
import Foundation

/// The weekly grid's measurements (docs/design.md §4.3, §5) and the arithmetic that places things with them. Pure,
/// so the drawing rules are tested without a screen. The vertical unit is `WeekLayout`'s: one minute, one point.
struct WeekGridMetrics: Equatable, Sendable {
    // MARK: - design.md §4.3 and §5

    /// The time axis on the leading side.
    static let gutterWidth: CGFloat = 34
    static let blockCornerRadius: CGFloat = 4
    static let blockPadding: CGFloat = 3
    /// How far a 42 item sits inside its column on each side, and the step of a cascade (§5.3).
    static let overlayInset: CGFloat = 2
    /// A lane narrower than this holds no text: the lanes are then drawn over each other instead (§5.3).
    static let minimumLaneWidth: CGFloat = 20
    /// A block is at least this tall to the finger, whatever its drawn height.
    static let minimumTapHeight: CGFloat = 44
    static let allDayRowHeight: CGFloat = 20
    static let maximumAllDayRows = 2
    static let conflictBadgeSize: CGFloat = 14
    /// The badge sticks out of the block's top trailing corner by this much.
    static let conflictBadgeOverhang: CGFloat = 4
    static let nowLineWidth: CGFloat = 1
    static let nowDotSize: CGFloat = 6
    static let todayCircleSize: CGFloat = 18
    static let eventBorderWidth: CGFloat = 1.5
    static let slotWindowBorderWidth: CGFloat = 1
    static let slotWindowFillOpacity = 0.08
    /// A block this tall shows one line of text, and two from `twoLineHeight` (§4.2).
    static let oneLineHeight: CGFloat = 15
    static let twoLineHeight: CGFloat = 30
    /// The placeholder a long press puts on an empty spot (§5.10): a solid accent outline over a light accent
    /// fill — a slot window is a dashed one over an 8% fill.
    static let placeholderBorderWidth: CGFloat = 2
    static let placeholderFillOpacity = 0.2

    // MARK: - What drawing needed beyond the document

    /// caption2 at the default size is 11 pt on a 13 pt line; the grid stays at that size (app-ios.md §8).
    static let textLineHeight: CGFloat = 13
    /// Keeps the blocks of neighbouring columns and lanes apart.
    static let columnGap: CGFloat = 1
    /// Room above the first hour line and below the last, for the hour label and a conflict badge.
    static let verticalMargin: CGFloat = 8
    /// The quarter-hour marks at the edge of the time axis.
    static let tickLength: CGFloat = 4
    /// Text narrower than this is cut off at the edge instead of ending in an ellipsis: in the 17 pt a 24 pt lane
    /// leaves, "N…" does not fit and a lone "…" says nothing.
    static let minimumEllipsisWidth: CGFloat = 28

    /// The whole grid's width, time axis included.
    let width: CGFloat
    /// Minutes after midnight at the top and bottom of the time axis (`WeekLayout.axisStart`, `axisEnd`).
    let axisStart: Int
    let axisEnd: Int

    init(width: CGFloat, axisStart: Int, axisEnd: Int) {
        self.width = width
        self.axisStart = axisStart
        self.axisEnd = axisEnd
    }

    /// The grid as drawn: the whole day (`WeekLayout.axisStart`, `axisEnd`).
    init(width: CGFloat) {
        self.init(width: width, axisStart: WeekLayout.axisStart, axisEnd: WeekLayout.axisEnd)
    }

    // MARK: - Columns and the axis

    /// `(width − 34) / 7`: about 48 pt on a 375 pt screen.
    var columnWidth: CGFloat { max((width - Self.gutterWidth) / 7, 0) }

    /// The seven columns together: the area blocks are placed in.
    var columnsWidth: CGFloat { columnWidth * 7 }

    /// The scrolling content's height: the axis with a margin at each end.
    var contentHeight: CGFloat { CGFloat(axisEnd - axisStart) + 2 * Self.verticalMargin }

    /// Where a minute of the day is, from the top of the scrolling content.
    func y(forMinute minute: Int) -> CGFloat {
        Self.verticalMargin + CGFloat(minute - axisStart)
    }

    /// The leading edge of a day's column, from the leading edge of Monday's.
    func columnX(_ dayIndex: Int) -> CGFloat {
        CGFloat(dayIndex) * columnWidth
    }

    // MARK: - A pressed spot

    /// The slot under a point of the columns area — x from Monday's leading edge, y from the top of the content:
    /// the column it is in, and the quarter hour at or before its minute. nil in the margins above and below the
    /// axis, where there is no time.
    func slot(at point: CGPoint) -> GridSlot? {
        guard columnWidth > 0 else { return nil }
        let dayIndex = min(max(Int((point.x / columnWidth).rounded(.down)), 0), 6)
        let minute = axisStart + Int((point.y - Self.verticalMargin).rounded(.down))
        guard minute >= axisStart, minute < axisEnd else { return nil }
        return GridSlot(dayIndex: dayIndex, minute: minute - minute % QuarterHour.step)
    }

    /// Where the placeholder of a pressed slot is drawn: its column, from the slot for an hour, cut where the
    /// axis ends.
    func placeholderFrame(for slot: GridSlot) -> CGRect {
        CGRect(
            x: columnX(slot.dayIndex),
            y: y(forMinute: slot.minute),
            width: max(columnWidth - Self.columnGap, 0),
            height: CGFloat(max(min(GridSlot.eventMinutes, axisEnd - slot.minute), 0))
        )
    }

    // MARK: - Blocks

    /// Whether `laneCount` lanes fit side by side in one column at the minimum width or more.
    func splitsLanes(_ laneCount: Int) -> Bool {
        laneCount > 1 && (columnWidth - Self.columnGap) / CGFloat(laneCount) >= Self.minimumLaneWidth
    }

    /// Where a block is drawn, in the columns area (x from Monday's leading edge, y from the top of the content).
    ///
    /// A 42 item sits 2 pt inside its column on both sides, over whatever is there (§5.3). Classes and events that
    /// overlap share the column in lanes while a lane keeps 20 pt; below that they are drawn over each other, each
    /// lane 2 pt further in than the one before. The height is the time, never adjusted.
    func frame(for block: WeekLayout.Block) -> CGRect {
        let usable = max(columnWidth - Self.columnGap, 0)
        var x: CGFloat = 0
        var blockWidth = usable
        if block.isOverlay {
            x = Self.overlayInset
            blockWidth = usable - 2 * Self.overlayInset
        } else if block.laneCount > 1 {
            if splitsLanes(block.laneCount) {
                let laneWidth = usable / CGFloat(block.laneCount)
                x = CGFloat(block.lane) * laneWidth
                blockWidth = laneWidth - (block.lane < block.laneCount - 1 ? Self.columnGap : 0)
            } else {
                let deepest = max((usable - Self.minimumLaneWidth) / 2, 0)
                x = min(CGFloat(block.lane) * Self.overlayInset, deepest)
                blockWidth = usable - 2 * x
            }
        }
        return CGRect(
            x: columnX(block.dayIndex) + x,
            y: y(forMinute: block.yStart),
            width: max(blockWidth, 0),
            height: CGFloat(block.height)
        )
    }

    /// What is drawn above what in a column: a later lane of a cascade over an earlier one, 42 items over all.
    static func zIndex(for block: WeekLayout.Block) -> Double {
        block.isOverlay ? 1000 : Double(block.lane)
    }

    /// The touch target of a block drawn in `frame`: as wide, at least 44 pt tall, centred on the block (§4.3).
    static func tapFrame(for frame: CGRect) -> CGRect {
        let missing = max(minimumTapHeight - frame.height, 0)
        return frame.insetBy(dx: 0, dy: -missing / 2)
    }

    /// How many lines of text a block of this height shows (§4.2): none under 15 pt, one under 30 pt, else two.
    static func textLineCount(forHeight height: CGFloat) -> Int {
        if height >= twoLineHeight { return 2 }
        return height >= oneLineHeight ? 1 : 0
    }

    /// The space above a block's text: the 3 pt padding, or what is left when the lines only just fit — a 30 pt
    /// block holds two 13 pt lines with 2 pt above and below.
    static func textTopPadding(forHeight height: CGFloat, lines: Int) -> CGFloat {
        max(min(blockPadding, (height - CGFloat(lines) * textLineHeight) / 2), 0)
    }

    /// Whether a block this wide cuts its text off at the edge rather than with an ellipsis.
    static func clipsText(forWidth width: CGFloat) -> Bool {
        width - 2 * blockPadding < minimumEllipsisWidth
    }

    /// How far the conflict badge sticks out past a block's trailing edge: 4 pt, less in Sunday's column so that
    /// it stays on the screen.
    func conflictBadgeOverhang(for frame: CGRect) -> CGFloat {
        max(min(Self.conflictBadgeOverhang, columnsWidth - frame.maxX), 0)
    }

    // MARK: - The all-day strip

    /// One cell of a day in the all-day strip.
    enum AllDayCell: Equatable, Identifiable, Sendable {
        case item(AgendaItem)
        /// `+n`: that many all-day events have no row of their own.
        case more(Int)

        var id: String {
            switch self {
            case .item(let item): item.id
            case .more: "more"
            }
        }
    }

    /// A day's all-day events as the strip shows them (§5.5): all of them up to two, otherwise the first and `+n`
    /// for the rest, so the strip never grows past two rows.
    static func allDayCells(for items: [AgendaItem]) -> [AllDayCell] {
        guard items.count > maximumAllDayRows else { return items.map(AllDayCell.item) }
        let shown = items.prefix(maximumAllDayRows - 1)
        return shown.map(AllDayCell.item) + [.more(items.count - shown.count)]
    }

    /// The rows the strip needs this week: none without all-day events (the strip is hidden), at most two.
    static func allDayRowCount(in layout: WeekLayout) -> Int {
        min(layout.days.map(\.allDay.count).max() ?? 0, maximumAllDayRows)
    }

    // MARK: - Now

    /// The column of the day `now` falls on; nil when that day is in another week.
    static func todayIndex(in layout: WeekLayout, now: Date) -> Int? {
        layout.days.first { $0.start <= now && now < $0.end }?.index
    }

    /// Now as wall-clock minutes of today; nil when today is in another week.
    static func nowMinute(in layout: WeekLayout, now: Date) -> Int? {
        guard todayIndex(in: layout, now: now) != nil else { return nil }
        return TimeRules.wallClockMinutes(now, in: layout.timeZone)
    }

    /// Whether the current-time line is drawn for this minute: only while it is on the axis (§5.4).
    func showsNowLine(atMinute minute: Int) -> Bool {
        (axisStart...axisEnd).contains(minute)
    }

    /// Where a week without today opens: 08:00.
    static let otherWeekFirstMinute = 8 * 60

    /// The minute the grid first shows at its top (§5.6): an hour before now when today is in the week (00:00 at
    /// the earliest), 08:00 in any other week. `nowMinute` is nil for a week without today.
    func firstScrollMinute(nowMinute: Int?) -> Int {
        let minute = nowMinute.map { $0 - 60 } ?? Self.otherWeekFirstMinute
        return min(max(minute, axisStart), axisEnd)
    }

    /// How far down the content `minute` is when it should sit at the top of the viewport, the margin above it
    /// still showing.
    func scrollOffset(forMinute minute: Int) -> CGFloat {
        CGFloat(max(minute - axisStart, 0))
    }
}
