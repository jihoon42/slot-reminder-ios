import Foundation
import Testing

@testable import SlotRemind

/// The grid geometry of docs/app-ios.md §7 and design.md §5.3/§5.6 as tables: lanes, overlays, midnight cuts,
/// the time axis, and the two zones that matter (Asia/Seoul without DST, Europe/Paris with it).
@Suite("WeekLayout")
struct WeekLayoutTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt

    /// Monday 2026-10-05 00:00 KST.
    static let seoulWeek = at(2026, 10, 5, 0, 0, in: seoul)
    /// Monday 2026-10-19 00:00 CEST: the week whose Sunday ends summer time.
    static let parisDSTWeek = at(2026, 10, 19, 0, 0, in: paris)

    /// A local wall-clock time in `zone`. Never called with a time inside a repeated DST hour.
    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, in zone: TimeZone) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        return TimeRules.calendar(in: zone).date(from: components) ?? .distantPast
    }

    static func classItem(_ id: Int64, _ start: Date, _ end: Date) -> AgendaItem {
        .classOccurrence(
            ClassOccurrence(
                itemID: id, timetableID: 1, title: "Class \(id)", color: nil, location: nil, startsAt: start,
                endsAt: end
            )
        )
    }

    static func eventItem(_ id: Int64, _ start: Date, _ end: Date, allDay: Bool = false) -> AgendaItem {
        .event(
            PersonalEvent(
                id: id, title: "Event \(id)", startsAt: start, endsAt: end, isAllDay: allDay, location: nil,
                memo: nil, color: nil
            )
        )
    }

    static func evaluationItem(_ id: Int64, _ start: Date, _ end: Date, conflicts: [ConflictRef] = []) -> AgendaItem {
        .evaluation(
            Evaluation(
                id: id, role: .corrector, status: .scheduled, beginAt: start, endAt: end, durationSeconds: 1800,
                project: nil, team: .init(id: 1, name: nil), correctorLogin: nil, correctedLogins: [],
                finalMark: nil, flagName: nil, filledAt: nil, cancelledAt: nil, conflicts: conflicts
            )
        )
    }

    static func slotItem(_ start: Date, _ end: Date, conflicts: [ConflictRef] = []) -> AgendaItem {
        .slotWindow(SlotWindow(beginAt: start, endAt: end, chunkCount: 4, conflicts: conflicts))
    }

    static func conflict(_ item: AgendaItem) -> ConflictRef {
        ConflictRef(
            kind: item.kind == .classOccurrence ? .classOccurrence : .event, id: nil, title: "x",
            startsAt: item.startsAt, endsAt: item.endsAt
        )
    }

    static func layout(_ items: [AgendaItem], week: Date = seoulWeek, zone: TimeZone = seoul) -> WeekLayout {
        WeekLayout(items: items, weekStart: week, timeZone: zone)
    }

    // MARK: - Shape

    @Test("an empty week has seven days and no blocks; the axis is the whole day")
    func emptyWeek() {
        let layout = Self.layout([])
        #expect(layout.days.count == 7)
        #expect(layout.days.map(\.index) == Array(0..<7))
        #expect(layout.days[0].start == Self.seoulWeek)
        #expect(layout.days[6].end == Self.at(2026, 10, 12, 0, 0, in: Self.seoul))
        #expect(layout.days.allSatisfy { $0.blocks.isEmpty && $0.allDay.isEmpty })
        #expect(WeekLayout.axisStart == 0)
        #expect(WeekLayout.axisEnd == 24 * 60)
        #expect(WeekLayout.axisHeight == 24 * 60)
        #expect(!layout.hasAllDayItems)
    }

    @Test("items outside the week are ignored")
    func outsideWeek() {
        let before = Self.eventItem(
            1, Self.at(2026, 10, 4, 10, 0, in: Self.seoul), Self.at(2026, 10, 4, 11, 0, in: Self.seoul))
        let after = Self.eventItem(
            2, Self.at(2026, 10, 12, 0, 0, in: Self.seoul), Self.at(2026, 10, 12, 1, 0, in: Self.seoul))
        let layout = Self.layout([before, after])
        #expect(layout.days.allSatisfy { $0.blocks.isEmpty })
    }

    // MARK: - Overlaps

    @Test("a class under an evaluation: the class keeps its column, the evaluation floats over it")
    func classUnderEvaluation() throws {
        let lesson = Self.classItem(
            11, Self.at(2026, 10, 5, 9, 0, in: Self.seoul), Self.at(2026, 10, 5, 10, 30, in: Self.seoul))
        let evaluation = Self.evaluationItem(
            9001, Self.at(2026, 10, 5, 9, 30, in: Self.seoul), Self.at(2026, 10, 5, 10, 0, in: Self.seoul),
            conflicts: [Self.conflict(lesson)]
        )
        let monday = Self.layout([evaluation, lesson]).days[0]
        #expect(monday.blocks.count == 2)

        let classBlock = try #require(monday.blocks.first)
        #expect(classBlock.kind == .classOccurrence)
        #expect(classBlock.yStart == 540)
        #expect(classBlock.yEnd == 630)
        #expect(classBlock.lane == 0)
        #expect(classBlock.laneCount == 1)
        #expect(!classBlock.isOverlay)
        #expect(!classBlock.hasConflict)

        let evaluationBlock = try #require(monday.blocks.last)
        #expect(evaluationBlock.kind == .evaluation)
        #expect(evaluationBlock.yStart == 570)
        #expect(evaluationBlock.yEnd == 600)
        #expect(evaluationBlock.isOverlay)
        #expect(evaluationBlock.lane == 0)
        #expect(evaluationBlock.laneCount == 1)
        #expect(evaluationBlock.hasConflict)
        #expect(evaluationBlock.id == "evaluation:9001#0")
    }

    @Test("a class beside an event: two lanes")
    func classBesideEvent() throws {
        let lesson = Self.classItem(
            11, Self.at(2026, 10, 6, 9, 0, in: Self.seoul), Self.at(2026, 10, 6, 10, 30, in: Self.seoul))
        let event = Self.eventItem(
            201, Self.at(2026, 10, 6, 10, 0, in: Self.seoul), Self.at(2026, 10, 6, 11, 0, in: Self.seoul))
        let tuesday = Self.layout([event, lesson]).days[1]
        #expect(tuesday.blocks.map(\.lane) == [0, 1])
        #expect(tuesday.blocks.map(\.laneCount) == [2, 2])
        #expect(tuesday.blocks.map(\.kind) == [.classOccurrence, .event])
        #expect(tuesday.blocks.allSatisfy { !$0.isOverlay && !$0.hasConflict })
    }

    @Test("class, event and evaluation together: lanes for the first two, an overlay for the third")
    func threeOverlapping() {
        let lesson = Self.classItem(
            11, Self.at(2026, 10, 7, 13, 0, in: Self.seoul), Self.at(2026, 10, 7, 14, 0, in: Self.seoul))
        let event = Self.eventItem(
            201, Self.at(2026, 10, 7, 13, 30, in: Self.seoul), Self.at(2026, 10, 7, 15, 0, in: Self.seoul))
        let evaluation = Self.evaluationItem(
            9002, Self.at(2026, 10, 7, 13, 45, in: Self.seoul), Self.at(2026, 10, 7, 14, 15, in: Self.seoul),
            conflicts: [Self.conflict(lesson), Self.conflict(event)]
        )
        let wednesday = Self.layout([evaluation, event, lesson]).days[2]
        #expect(wednesday.blocks.map(\.kind) == [.classOccurrence, .event, .evaluation])
        #expect(wednesday.blocks.map(\.lane) == [0, 1, 0])
        #expect(wednesday.blocks.map(\.laneCount) == [2, 2, 1])
        #expect(wednesday.blocks.map(\.isOverlay) == [false, false, true])
        #expect(wednesday.blocks.map(\.hasConflict) == [false, false, true])
    }

    @Test("lanes are assigned greedily and counted per run of overlapping blocks")
    func laneGreedy() {
        let a = Self.eventItem(
            1, Self.at(2026, 10, 8, 9, 0, in: Self.seoul), Self.at(2026, 10, 8, 11, 0, in: Self.seoul))
        let b = Self.eventItem(
            2, Self.at(2026, 10, 8, 10, 0, in: Self.seoul), Self.at(2026, 10, 8, 12, 0, in: Self.seoul))
        let c = Self.eventItem(
            3, Self.at(2026, 10, 8, 11, 0, in: Self.seoul), Self.at(2026, 10, 8, 13, 0, in: Self.seoul))
        let d = Self.eventItem(
            4, Self.at(2026, 10, 8, 15, 0, in: Self.seoul), Self.at(2026, 10, 8, 16, 0, in: Self.seoul))
        let thursday = Self.layout([d, c, b, a]).days[3]
        #expect(thursday.blocks.map(\.item.id) == ["event:1", "event:2", "event:3", "event:4"])
        #expect(thursday.blocks.map(\.lane) == [0, 1, 0, 0], "C reuses A's lane: 9–11 and 11–13 do not overlap")
        #expect(thursday.blocks.map(\.laneCount) == [2, 2, 2, 1], "D overlaps nothing and keeps the full column")
    }

    @Test("two overlays overlapping each other stay full width")
    func overlaysDoNotSplit() {
        let window = Self.slotItem(
            Self.at(2026, 10, 9, 14, 0, in: Self.seoul), Self.at(2026, 10, 9, 16, 0, in: Self.seoul))
        let evaluation = Self.evaluationItem(
            1, Self.at(2026, 10, 9, 14, 30, in: Self.seoul), Self.at(2026, 10, 9, 15, 0, in: Self.seoul))
        let friday = Self.layout([window, evaluation]).days[4]
        #expect(friday.blocks.map(\.kind) == [.slotWindow, .evaluation])
        #expect(friday.blocks.allSatisfy { $0.isOverlay && $0.lane == 0 && $0.laneCount == 1 })
    }

    @Test("conflicts come from the server only; overlapping in time does not set the badge")
    func conflictsAreNotRecomputed() {
        let lesson = Self.classItem(
            11, Self.at(2026, 10, 5, 9, 0, in: Self.seoul), Self.at(2026, 10, 5, 10, 0, in: Self.seoul))
        let evaluation = Self.evaluationItem(
            9001, Self.at(2026, 10, 5, 9, 0, in: Self.seoul), Self.at(2026, 10, 5, 10, 0, in: Self.seoul))
        let monday = Self.layout([lesson, evaluation]).days[0]
        #expect(monday.blocks.allSatisfy { !$0.hasConflict })
    }

    // MARK: - Midnight

    @Test("an item across midnight becomes two blocks: one ends at 24:00, the next starts at 00:00")
    func midnightCrossing() throws {
        let night = Self.eventItem(
            203, Self.at(2026, 10, 8, 23, 0, in: Self.seoul), Self.at(2026, 10, 9, 1, 0, in: Self.seoul))
        let layout = Self.layout([night])
        let thursday = try #require(layout.days[3].blocks.first)
        let friday = try #require(layout.days[4].blocks.first)
        #expect(thursday.yStart == 1380)
        #expect(thursday.yEnd == 1440)
        #expect(thursday.continues)
        #expect(!thursday.isContinuation)
        #expect(thursday.id == "event:203#3")
        #expect(friday.yStart == 0)
        #expect(friday.yEnd == 60)
        #expect(friday.isContinuation)
        #expect(!friday.continues)
        #expect(friday.id == "event:203#4")
    }

    @Test("Sunday into Monday: this week keeps the Sunday part, next week draws the Monday part")
    func sundayIntoMonday() throws {
        let item = Self.eventItem(
            204, Self.at(2026, 10, 11, 23, 30, in: Self.seoul), Self.at(2026, 10, 12, 0, 30, in: Self.seoul))
        let thisWeek = Self.layout([item])
        let sunday = try #require(thisWeek.days[6].blocks.first)
        #expect(sunday.yStart == 1410)
        #expect(sunday.yEnd == 1440)
        #expect(sunday.continues)
        #expect(thisWeek.days.dropLast().allSatisfy { $0.blocks.isEmpty })

        let nextWeek = Self.layout([item], week: TimeRules.weekStart(Self.seoulWeek, offsetBy: 1, in: Self.seoul))
        let monday = try #require(nextWeek.days[0].blocks.first)
        #expect(monday.yStart == 0)
        #expect(monday.yEnd == 30)
        #expect(monday.isContinuation)
        #expect(!monday.continues)
        #expect(nextWeek.days.dropFirst().allSatisfy { $0.blocks.isEmpty })
    }

    @Test("a multi-day item fills the middle day")
    func multiDay() throws {
        let item = Self.eventItem(
            1, Self.at(2026, 10, 6, 22, 0, in: Self.seoul), Self.at(2026, 10, 8, 2, 0, in: Self.seoul))
        let layout = Self.layout([item])
        let tuesday = try #require(layout.days[1].blocks.first)
        let wednesday = try #require(layout.days[2].blocks.first)
        let thursday = try #require(layout.days[3].blocks.first)
        #expect((tuesday.yStart, tuesday.yEnd, tuesday.continues, tuesday.isContinuation) == (1320, 1440, true, false))
        #expect(
            (wednesday.yStart, wednesday.yEnd, wednesday.continues, wednesday.isContinuation) == (0, 1440, true, true))
        #expect((thursday.yStart, thursday.yEnd, thursday.continues, thursday.isContinuation) == (0, 120, false, true))
    }

    @Test("all-day events go to the all-day strip of every day they touch, never to the grid")
    func allDay() {
        let oneDay = Self.eventItem(
            202, Self.at(2026, 10, 9, 0, 0, in: Self.seoul), Self.at(2026, 10, 10, 0, 0, in: Self.seoul), allDay: true
        )
        let twoDays = Self.eventItem(
            205, Self.at(2026, 10, 10, 0, 0, in: Self.seoul), Self.at(2026, 10, 12, 0, 0, in: Self.seoul), allDay: true
        )
        let layout = Self.layout([oneDay, twoDays])
        #expect(layout.days.allSatisfy { $0.blocks.isEmpty })
        #expect(
            layout.days.map { $0.allDay.map(\.id) } == [[], [], [], [], ["event:202"], ["event:205"], ["event:205"]])
        #expect(layout.hasAllDayItems)
    }

    // MARK: - What can still be booked

    @Test("given now, a slot window is drawn from the next quarter hour and a past one not at all; the rest stays")
    func remainingWindows() throws {
        let pastWindow = Self.slotItem(
            Self.at(2026, 10, 5, 10, 0, in: Self.seoul), Self.at(2026, 10, 5, 11, 0, in: Self.seoul))
        let underWay = Self.slotItem(
            Self.at(2026, 10, 7, 10, 0, in: Self.seoul), Self.at(2026, 10, 7, 11, 0, in: Self.seoul))
        let pastEvaluation = Self.evaluationItem(
            1, Self.at(2026, 10, 5, 9, 0, in: Self.seoul), Self.at(2026, 10, 5, 9, 30, in: Self.seoul))
        let pastClass = Self.classItem(
            2, Self.at(2026, 10, 6, 9, 0, in: Self.seoul), Self.at(2026, 10, 6, 10, 0, in: Self.seoul))
        let now = Self.at(2026, 10, 7, 10, 7, in: Self.seoul)
        let layout = WeekLayout(
            items: [pastWindow, underWay, pastEvaluation, pastClass], weekStart: Self.seoulWeek,
            timeZone: Self.seoul, now: now)
        #expect(layout.days[0].blocks.map(\.item.id) == [pastEvaluation.id], "the past window is gone")
        #expect(layout.days[1].blocks.map(\.item.id) == [pastClass.id])
        let wednesday = try #require(layout.days[2].blocks.first)
        #expect(wednesday.yStart == 615 && wednesday.yEnd == 660, "from 10:15, the quarter hour after 10:07")
        #expect(
            wednesday.item.id
                == "slot_window:\(Int(Self.at(2026, 10, 7, 10, 15, in: Self.seoul).timeIntervalSince1970))")
        let whole = WeekLayout(items: [pastWindow, underWay], weekStart: Self.seoulWeek, timeZone: Self.seoul)
        #expect(whole.days[0].blocks.count == 1 && whole.days[2].blocks.first?.yStart == 600, "without now, whole")
    }

    // MARK: - Axis

    @Test(
        "the axis is the whole day whatever the items: an early or a late one is placed at its minutes, nothing grows",
        arguments: [
            (6, 40, 7, 30, 400, 450),  // 06:40, once below the 08:00 the axis began at
            (21, 0, 23, 30, 1260, 1410),  // 23:30, once past the 22:00 it ended at
            (0, 0, 0, 15, 0, 15),  // the first quarter of the day
            (23, 45, 24, 0, 1425, 1440),  // the last: ends at midnight without going on
            (10, 0, 11, 0, 600, 660),
        ]
    )
    func axis(startHour: Int, startMinute: Int, endHour: Int, endMinute: Int, yStart: Int, yEnd: Int) throws {
        let item = Self.eventItem(
            1, Self.at(2026, 10, 7, startHour, startMinute, in: Self.seoul),
            Self.at(2026, 10, 7, endHour, endMinute, in: Self.seoul)
        )
        let layout = Self.layout([item])
        let block = try #require(layout.days[2].blocks.first)
        #expect(block.yStart == yStart)
        #expect(block.yEnd == yEnd)
        #expect(!block.continues && !block.isContinuation)
        #expect(layout.days[3].blocks.isEmpty)
        #expect(WeekLayout.axisStart == 0 && WeekLayout.axisEnd == 1440)
    }

    @Test("an end with seconds rounds up to the next minute")
    func secondsRoundUp() throws {
        let start = Self.at(2026, 10, 7, 10, 0, in: Self.seoul)
        let item = Self.eventItem(1, start.addingTimeInterval(20), start.addingTimeInterval(45 * 60 + 20))
        let block = try #require(Self.layout([item]).days[2].blocks.first)
        #expect(block.yStart == 600)
        #expect(block.yEnd == 646)
    }

    // MARK: - Zones

    @Test("UTC instants land in the Seoul columns")
    func seoulColumns() throws {
        let formatter = ISO8601DateFormatter()
        let mondayNine = try #require(formatter.date(from: "2026-10-05T00:00:00Z"))  // Mon 09:00 KST
        let sundayLate = try #require(formatter.date(from: "2026-10-11T14:00:00Z"))  // Sun 23:00 KST
        let layout = Self.layout([
            Self.classItem(1, mondayNine, mondayNine.addingTimeInterval(5400)),
            Self.slotItem(sundayLate, sundayLate.addingTimeInterval(1800)),
        ])
        let monday = try #require(layout.days[0].blocks.first)
        let sunday = try #require(layout.days[6].blocks.first)
        #expect((monday.yStart, monday.yEnd) == (540, 630))
        #expect((sunday.yStart, sunday.yEnd) == (1380, 1410))
        #expect(layout.days[1...5].allSatisfy { $0.blocks.isEmpty })
    }

    /// Europe/Paris leaves summer time on Sunday 2026-10-25 at 03:00 CEST (→ 02:00 CET): that Sunday is 25 hours
    /// long. Columns and wall-clock minutes stay right on both sides of the change; only an item inside the repeated
    /// 02:00–03:00 hour would be drawn at the same minutes as one in the other pass of that hour (§7).
    @Test("the Paris week that ends summer time keeps seven correct columns")
    func parisDSTWeek() throws {
        let formatter = ISO8601DateFormatter()
        let week = Self.parisDSTWeek
        #expect(week == formatter.date(from: "2026-10-18T22:00:00Z"))

        let mondayNine = Self.at(2026, 10, 19, 9, 0, in: Self.paris)  // 07:00Z, CEST
        let sundayTen = Self.at(2026, 10, 25, 10, 0, in: Self.paris)  // 09:00Z, CET: after the change
        let sundayEarly = Self.at(2026, 10, 25, 1, 30, in: Self.paris)  // 23:30Z Saturday, CEST: before the change
        let saturdayNight = Self.at(2026, 10, 24, 23, 0, in: Self.paris)  // runs into Sunday 00:30 CEST
        let nextMonday = Self.at(2026, 10, 26, 9, 0, in: Self.paris)  // 08:00Z: next week, must be dropped
        #expect(sundayTen == formatter.date(from: "2026-10-25T09:00:00Z"))
        #expect(sundayEarly == formatter.date(from: "2026-10-24T23:30:00Z"))

        let layout = Self.layout(
            [
                Self.classItem(1, mondayNine, mondayNine.addingTimeInterval(3600)),
                Self.evaluationItem(2, sundayTen, sundayTen.addingTimeInterval(1800)),
                Self.slotItem(sundayEarly, sundayEarly.addingTimeInterval(900)),
                Self.eventItem(3, saturdayNight, saturdayNight.addingTimeInterval(5400)),
                Self.eventItem(4, nextMonday, nextMonday.addingTimeInterval(3600)),
            ],
            week: week,
            zone: Self.paris
        )

        #expect(layout.days[6].start == formatter.date(from: "2026-10-24T22:00:00Z"))
        #expect(layout.days[6].end == formatter.date(from: "2026-10-25T23:00:00Z"), "a 25-hour Sunday")
        #expect(layout.days[0].blocks.map { [$0.yStart, $0.yEnd] } == [[540, 600]])
        #expect(layout.days[5].blocks.map { [$0.yStart, $0.yEnd] } == [[1380, 1440]])
        #expect(layout.days[5].blocks.map(\.continues) == [true])
        let sunday = layout.days[6].blocks
        #expect(
            sunday.map(\.item.id) == [
                "event:3", "slot_window:\(Int(sundayEarly.timeIntervalSince1970))", "evaluation:2",
            ])
        #expect(sunday.map { [$0.yStart, $0.yEnd] } == [[0, 30], [90, 105], [600, 630]])
        #expect(sunday[0].isContinuation)
        #expect(layout.days.flatMap(\.blocks).allSatisfy { $0.item.id != "event:4" })
    }
}
