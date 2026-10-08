import Foundation

/// The weekly grid's geometry (docs/app-ios.md §7, design.md §5): a pure function of the agenda items, the week
/// start and the display zone. Nothing here knows the screen width or the current time; `WeekGrid` (3b) draws it.
///
/// Vertical unit: wall-clock minutes after local midnight, 1 minute = 1 point. On the 25-hour day a DST transition
/// makes (Europe/Paris, Sunday 2026-10-25) the hour 02:00–03:00 passes twice and maps onto the same minutes, so
/// items inside that hour can overlap; every other time of that day is exact. Apple Calendar draws the same way.
///
/// The time axis is always the whole day, 00:00–24:00 (design.md §5.6): a 42 cluster is open around the clock,
/// so there is no daytime range to grow from.
struct WeekLayout: Equatable, Sendable {
    /// Minutes after midnight the time axis begins at.
    static let axisStart = 0
    /// Minutes after midnight the axis ends at.
    static let axisEnd = TimeRules.minutesPerDay
    static let axisHeight = axisEnd - axisStart

    struct Block: Identifiable, Equatable, Sendable {
        /// `<item id>#<day index>`: an item cut at midnight gives one block per column.
        let id: String
        let item: AgendaItem
        /// 0 = Monday … 6 = Sunday.
        let dayIndex: Int
        /// Wall-clock minutes after local midnight, the start rounded down; 1 minute = 1 pt.
        let yStart: Int
        /// Wall-clock minutes after local midnight, the end rounded up; 1440 when the item runs past midnight.
        let yEnd: Int
        /// Column split among classes and events that overlap each other; 0 of 1 when nothing overlaps.
        let lane: Int
        let laneCount: Int
        /// Evaluations and slot windows: drawn over the others at full width, never given a lane (design.md §5.3).
        let isOverlay: Bool
        /// The server found overlapping classes or events (`conflicts`): the badge of design.md §5.3.
        let hasConflict: Bool
        /// Ends at midnight and goes on in the next column.
        let continues: Bool
        /// Started in an earlier column; this part begins at 00:00.
        let isContinuation: Bool

        var kind: AgendaItem.Kind { item.kind }
        var height: Int { yEnd - yStart }
    }

    struct Day: Identifiable, Equatable, Sendable {
        /// 0 = Monday … 6 = Sunday.
        let index: Int
        /// Local midnight.
        let start: Date
        /// The next local midnight (exclusive); 25 hours after `start` on a DST-ending Sunday.
        let end: Date
        /// Classes and events first (lanes assigned), then evaluations and slot windows; each group in start order.
        let blocks: [Block]
        /// All-day events touching this day, in input order.
        let allDay: [AgendaItem]

        var id: Int { index }
    }

    let weekStart: Date
    let timeZone: TimeZone
    let days: [Day]

    var hasAllDayItems: Bool { days.contains { !$0.allDay.isEmpty } }

    /// - Parameters:
    ///   - items: any agenda items; those outside the week are ignored, so a cached agenda can be passed whole.
    ///   - weekStart: a Monday 00:00 in `timeZone` (`TimeRules.weekStart`).
    ///   - now: when given, slot windows lose the part that has begun by the quarter hour at or after it
    ///     (`AgendaItem.remaining`, docs/app-ios.md §4); the layout then changes only every quarter hour. nil
    ///     draws every window whole.
    init(items: [AgendaItem], weekStart: Date, timeZone: TimeZone, now: Date? = nil) {
        self.weekStart = weekStart
        self.timeZone = timeZone
        let items = now.map { AgendaItem.remaining(items, after: $0, in: timeZone) } ?? items

        var boundaries = [weekStart]
        for _ in 0..<7 {
            boundaries.append(TimeRules.day(boundaries[boundaries.count - 1], offsetBy: 1, in: timeZone))
        }
        let weekEnd = boundaries[7]

        var segments = Array(repeating: [Segment](), count: 7)
        var allDay = Array(repeating: [AgendaItem](), count: 7)

        for item in items where item.endsAt > item.startsAt && item.startsAt < weekEnd && item.endsAt > weekStart {
            for day in 0..<7 {
                let dayStart = boundaries[day]
                let dayEnd = boundaries[day + 1]
                guard item.startsAt < dayEnd, item.endsAt > dayStart else { continue }
                if item.isAllDay {
                    allDay[day].append(item)
                    continue
                }
                let yStart =
                    item.startsAt <= dayStart ? 0 : TimeRules.wallClockMinutes(item.startsAt, in: timeZone)
                let yEnd =
                    item.endsAt >= dayEnd
                    ? TimeRules.minutesPerDay : TimeRules.wallClockMinutesRoundedUp(item.endsAt, in: timeZone)
                segments[day].append(
                    Segment(
                        item: item,
                        yStart: yStart,
                        yEnd: max(yEnd, yStart + 1),
                        continues: item.endsAt > dayEnd,
                        isContinuation: item.startsAt < dayStart
                    )
                )
            }
        }

        days = (0..<7).map { day in
            Day(
                index: day,
                start: boundaries[day],
                end: boundaries[day + 1],
                blocks: Self.blocks(for: segments[day], dayIndex: day),
                allDay: allDay[day]
            )
        }
    }

    /// One item's share of one column, before lanes are known.
    private struct Segment {
        let item: AgendaItem
        let yStart: Int
        let yEnd: Int
        let continues: Bool
        let isContinuation: Bool

        func block(dayIndex: Int, lane: Int, laneCount: Int) -> Block {
            Block(
                id: "\(item.id)#\(dayIndex)",
                item: item,
                dayIndex: dayIndex,
                yStart: yStart,
                yEnd: yEnd,
                lane: lane,
                laneCount: laneCount,
                isOverlay: item.isIntraItem,
                hasConflict: item.hasConflict,
                continues: continues,
                isContinuation: isContinuation
            )
        }
    }

    private static func ordered(_ segments: [Segment]) -> [Segment] {
        segments.sorted { lhs, rhs in
            if lhs.yStart != rhs.yStart { return lhs.yStart < rhs.yStart }
            if lhs.yEnd != rhs.yEnd { return lhs.yEnd > rhs.yEnd }
            return lhs.item.id < rhs.item.id
        }
    }

    /// Interval partitioning, greedy (docs/app-ios.md §7): classes and events in start order each take the lowest
    /// lane that is free by their start. `laneCount` is the number of lanes a run of overlapping blocks ended up
    /// with, so a block that overlaps nothing keeps the full column. Intervals are half-open: 10–11 and 11–12
    /// share a lane. 42 items are not part of this; they come after, as overlays at full width.
    private static func blocks(for segments: [Segment], dayIndex: Int) -> [Block] {
        let laid = ordered(segments.filter { !$0.item.isIntraItem })
        let overlays = ordered(segments.filter { $0.item.isIntraItem })

        var blocks: [Block] = []
        var cluster: [(segment: Segment, lane: Int)] = []
        var laneEnds: [Int] = []
        var clusterEnd = Int.min

        func flush() {
            let laneCount = (cluster.map(\.lane).max() ?? 0) + 1
            blocks += cluster.map { $0.segment.block(dayIndex: dayIndex, lane: $0.lane, laneCount: laneCount) }
            cluster = []
            laneEnds = []
        }

        for segment in laid {
            if !cluster.isEmpty, segment.yStart >= clusterEnd {
                flush()
            }
            let lane = laneEnds.firstIndex { $0 <= segment.yStart } ?? laneEnds.count
            if lane == laneEnds.count {
                laneEnds.append(segment.yEnd)
            } else {
                laneEnds[lane] = segment.yEnd
            }
            cluster.append((segment, lane))
            clusterEnd = max(clusterEnd, segment.yEnd)
        }
        flush()

        blocks += overlays.map { $0.block(dayIndex: dayIndex, lane: 0, laneCount: 1) }
        return blocks
    }
}
