import Foundation
import Testing

@testable import SlotRemind

/// The Upcoming list's selection (docs/app-ios.md §4) over the synthetic agenda: Wednesday 2026-10-07 12:00 KST.
@Suite("UpcomingSections")
struct UpcomingSectionsTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// 2026-10-07T03:00:00Z.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    static func day(_ month: Int, _ day: Int) -> Date {
        TimeRules.calendar(in: seoul).date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    @Test("keeps evaluations, slot windows and events from now through 14 days, grouped by local day")
    func selection() throws {
        let agenda = try AgendaModelTests.decodeAgenda()
        let sections = UpcomingSections.make(items: agenda.items, now: Self.now, timeZone: Self.seoul)
        #expect(
            sections.map(\.day) == [
                Self.day(10, 7), Self.day(10, 8), Self.day(10, 9), Self.day(10, 11), Self.day(10, 17),
            ])
        #expect(
            sections.map { $0.items.map(\.id) } == [
                // Under way at noon, 11:30–12:30 KST: shown from 12:00, the part that is left to book.
                ["slot_window:1791342000"],
                ["evaluation:9002", "event:203"],
                ["event:202"],  // the all-day event, on the day it starts
                ["event:204"],
                ["slot_window:1792213200"],
            ]
        )
        let ids = Set(sections.flatMap { $0.items.map(\.id) })
        #expect(!ids.contains("class:11:1791158400"), "classes stay in the week view")
        #expect(!ids.contains("evaluation:9004"), "over")
        #expect(!ids.contains("evaluation:9001"), "over")
        #expect(!ids.contains("evaluation:9003"), "cancelled")
        #expect(!ids.contains("slot_window:1792630800"), "2026-10-22 is past the 14-day horizon")
    }

    @Test("the horizon is 14 local days from today, start exclusive")
    func horizon() {
        let horizon = TimeRules.day(TimeRules.startOfDay(Self.now, in: Self.seoul), offsetBy: 14, in: Self.seoul)
        let justInside = AgendaItem.slotWindow(
            SlotWindow(
                beginAt: horizon.addingTimeInterval(-60), endAt: horizon.addingTimeInterval(840), chunkCount: 1,
                conflicts: [])
        )
        let onTheLine = AgendaItem.slotWindow(
            SlotWindow(beginAt: horizon, endAt: horizon.addingTimeInterval(900), chunkCount: 1, conflicts: [])
        )
        let sections = UpcomingSections.make(items: [onTheLine, justInside], now: Self.now, timeZone: Self.seoul)
        #expect(sections.flatMap { $0.items.map(\.id) } == [justInside.id])
    }

    @Test("a slot window keeps the chunks after the cut, and has no row once they are gone")
    func slotWindowsLoseTheirPast() throws {
        let begin = Self.now.addingTimeInterval(-30 * 60)
        let underWay = AgendaItem.slotWindow(
            SlotWindow(beginAt: begin, endAt: Self.now.addingTimeInterval(30 * 60), chunkCount: 4, conflicts: []))
        let over = AgendaItem.slotWindow(
            SlotWindow(beginAt: begin, endAt: Self.now.addingTimeInterval(10 * 60), chunkCount: 3, conflicts: []))
        let evaluation = try #require(
            AgendaModelTests.decodeAgenda().items.first { $0.id == "evaluation:9002" })
        // 12:05: the cut is 12:15, so the window under way keeps one chunk and the one ending 12:10 is gone.
        let now = Self.now.addingTimeInterval(5 * 60)
        let sections = UpcomingSections.make(items: [underWay, over, evaluation], now: now, timeZone: Self.seoul)
        let items = sections.flatMap(\.items)
        #expect(items.map(\.id) == ["slot_window:1791342900", evaluation.id])
        guard case .slotWindow(let window) = items.first else { return }
        #expect(window.beginAt == Self.now.addingTimeInterval(15 * 60) && window.chunkCount == 1)
    }

    @Test("an item that started yesterday and is still on sits under today")
    func underWaySinceYesterday() {
        let start = Self.day(10, 6).addingTimeInterval(22 * 3600)
        let item = AgendaItem.event(
            PersonalEvent(
                id: 1, title: "Hackathon", startsAt: start, endsAt: Self.now.addingTimeInterval(3600), isAllDay: false,
                location: nil, memo: nil, color: nil
            )
        )
        let sections = UpcomingSections.make(items: [item], now: Self.now, timeZone: Self.seoul)
        #expect(sections.map(\.day) == [Self.day(10, 7)])
    }

    @Test("an item is listed once even when two cached weeks hold it")
    func deduplicates() throws {
        let agenda = try AgendaModelTests.decodeAgenda()
        let sections = UpcomingSections.make(items: agenda.items + agenda.items, now: Self.now, timeZone: Self.seoul)
        #expect(sections.flatMap(\.items).count == 6)
    }

    @Test("within a day: start time, then event before evaluation before slot window")
    func order() {
        let start = Self.now.addingTimeInterval(3600)
        let window = AgendaItem.slotWindow(
            SlotWindow(beginAt: start, endAt: start.addingTimeInterval(900), chunkCount: 1, conflicts: []))
        let event = AgendaItem.event(
            PersonalEvent(
                id: 5, title: "x", startsAt: start, endsAt: start.addingTimeInterval(900), isAllDay: false,
                location: nil, memo: nil, color: nil)
        )
        let later = AgendaItem.event(
            PersonalEvent(
                id: 6, title: "y", startsAt: start.addingTimeInterval(60), endsAt: start.addingTimeInterval(900),
                isAllDay: false, location: nil, memo: nil, color: nil)
        )
        let sections = UpcomingSections.make(items: [later, window, event], now: Self.now, timeZone: Self.seoul)
        #expect(sections.flatMap { $0.items.map(\.id) } == ["event:5", window.id, "event:6"])
    }
}
