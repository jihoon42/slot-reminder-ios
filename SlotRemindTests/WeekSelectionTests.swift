import CoreGraphics
import Foundation
import Testing

@testable import SlotRemind

/// Moving between weeks in the grid (docs/app-ios.md §4): the arrows and swipes, "Today", and what overlays an
/// empty grid.
@Suite("WeekSelection")
struct WeekSelectionTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt

    static func monday(_ month: Int, _ day: Int, in zone: TimeZone = seoul) -> Date {
        TimeRules.calendar(in: zone).date(from: DateComponents(year: 2026, month: month, day: day)) ?? .distantPast
    }

    @Test("the grid follows the week with today in it until the user moves")
    func followsToday() {
        let selection = WeekSelection()
        #expect(selection.pinned == nil)
        #expect(selection.weekStart(current: Self.monday(10, 5)) == Self.monday(10, 5))
        #expect(selection.weekStart(current: Self.monday(10, 12)) == Self.monday(10, 12), "a new week turns it over")
        #expect(selection.showsCurrentWeek(current: Self.monday(10, 5)))
    }

    @Test("moving goes by whole weeks, and coming back to this week follows today again")
    func moving() {
        let current = Self.monday(10, 5)
        var selection = WeekSelection()
        selection.move(by: 1, current: current, timeZone: Self.seoul)
        #expect(selection.weekStart(current: current) == Self.monday(10, 12))
        #expect(!selection.showsCurrentWeek(current: current))
        selection.move(by: 2, current: current, timeZone: Self.seoul)
        #expect(selection.weekStart(current: current) == Self.monday(10, 26))
        selection.move(by: -4, current: current, timeZone: Self.seoul)
        #expect(selection.weekStart(current: current) == Self.monday(9, 28))
        selection.move(by: 1, current: current, timeZone: Self.seoul)
        #expect(selection.pinned == nil, "back on the current week")
        #expect(selection.showsCurrentWeek(current: current))
    }

    @Test("a week is seven local days, also across the end of summer time")
    func movingAcrossDST() {
        let current = Self.monday(10, 19, in: Self.paris)
        var selection = WeekSelection()
        selection.move(by: 1, current: current, timeZone: Self.paris)
        let next = selection.weekStart(current: current)
        #expect(next == Self.monday(10, 26, in: Self.paris))
        #expect(next.timeIntervalSince(current) == 169 * 3600, "that week has 25 hours on its Sunday")
    }

    @Test("Today goes back to this week from another one, and scrolls to now on this week")
    func todayButton() {
        let current = Self.monday(10, 5)
        var selection = WeekSelection()
        #expect(selection.todayAction(current: current) == .scrollToNow)
        selection.move(by: -1, current: current, timeZone: Self.seoul)
        #expect(selection.todayAction(current: current) == .showCurrentWeek)
        selection.showCurrentWeek()
        #expect(selection.pinned == nil)
        #expect(selection.todayAction(current: current) == .scrollToNow)
    }

    @Test("a week the user moved to becomes the current one when its Monday comes")
    func pinnedWeekArrives() {
        var selection = WeekSelection()
        selection.move(by: 1, current: Self.monday(10, 5), timeZone: Self.seoul)
        #expect(selection.showsCurrentWeek(current: Self.monday(10, 12)))
        #expect(selection.todayAction(current: Self.monday(10, 12)) == .scrollToNow)
    }

    @Test(
        "a drag changes the week only when it is long and clearly sideways",
        arguments: [
            (-80.0, 10.0, 1), (80.0, -10.0, -1), (-48.0, 0.0, 1), (48.0, 20.0, -1),
            (-47.0, 0.0, nil), (-80.0, 40.0, nil), (-80.0, -60.0, nil), (0.0, 300.0, nil), (30.0, 200.0, nil),
        ] as [(Double, Double, Int?)]
    )
    func swipe(width: Double, height: Double, expected: Int?) {
        #expect(WeekSwipe.weekDelta(for: CGSize(width: width, height: height)) == expected)
    }

    @Test("an empty grid says why: loading the first time, nothing scheduled once loaded")
    func placeholder() {
        let weekStart = Self.monday(10, 5)
        let empty = WeekLayout(items: [], weekStart: weekStart, timeZone: Self.seoul)
        let busy = WeekLayout(
            items: SampleAgenda.items(.slotWindowsOnly, weekStart: weekStart, timeZone: Self.seoul),
            weekStart: weekStart, timeZone: Self.seoul)
        let allDayOnly = WeekLayout(
            items: SampleAgenda.items(.allDay, weekStart: weekStart, timeZone: Self.seoul).filter(\.isAllDay),
            weekStart: weekStart, timeZone: Self.seoul)

        #expect(WeekPlaceholder.make(isLoaded: false, isLoading: true, layout: empty) == .loading)
        #expect(WeekPlaceholder.make(isLoaded: false, isLoading: false, layout: empty) == nil, "could not be loaded")
        #expect(WeekPlaceholder.make(isLoaded: true, isLoading: false, layout: empty) == .empty)
        #expect(WeekPlaceholder.make(isLoaded: true, isLoading: true, layout: empty) == .empty, "a refresh under way")
        #expect(WeekPlaceholder.make(isLoaded: true, isLoading: false, layout: busy) == nil)
        #expect(WeekPlaceholder.make(isLoaded: true, isLoading: false, layout: allDayOnly) == nil)
    }
}
