import CoreGraphics
import Foundation

/// Which week the grid shows (docs/app-ios.md §4): the one with today in it until the user moves, then the Monday
/// they moved to. Following today rather than remembering its Monday means the grid turns over by itself when a new
/// week begins.
struct WeekSelection: Equatable, Sendable {
    /// What the "Today" button does (docs/app-ios.md §4).
    enum TodayAction: Equatable, Sendable {
        /// Another week is showing: go back to this one.
        case showCurrentWeek
        /// This week is showing: scroll to an hour before now.
        case scrollToNow
    }

    /// nil follows today; otherwise a Monday 00:00 in the display zone.
    private(set) var pinned: Date?

    /// The Monday 00:00 to show, given the Monday of the week with today in it.
    func weekStart(current: Date) -> Date {
        pinned ?? current
    }

    func showsCurrentWeek(current: Date) -> Bool {
        weekStart(current: current) == current
    }

    /// Moves by whole weeks. Arriving at the current week goes back to following today.
    mutating func move(by weeks: Int, current: Date, timeZone: TimeZone) {
        let target = TimeRules.weekStart(weekStart(current: current), offsetBy: weeks, in: timeZone)
        pinned = target == current ? nil : target
    }

    mutating func showCurrentWeek() {
        pinned = nil
    }

    /// The week with `date` in it (a tapped notification, docs/app-ios.md §5.3): pinned, unless it is the current
    /// week, which is followed.
    mutating func show(weekContaining date: Date, current: Date, timeZone: TimeZone) {
        let target = TimeRules.weekStart(containing: date, in: timeZone)
        pinned = target == current ? nil : target
    }

    func todayAction(current: Date) -> TodayAction {
        showsCurrentWeek(current: current) ? .scrollToNow : .showCurrentWeek
    }
}

/// When the grid goes to its first scroll position by itself (docs/design.md §5.6): when it first shows, and once
/// more when the week it shows has been loaded for the first time, from the cache or the server. The grid is on
/// screen before its week is read; a week that arrives with all-day events puts the strip above the time axis, the
/// scrolling area gets that much shorter, and a first position at the end of the axis is left with its last hour
/// under the tab bar. After that the position is the user's.
struct WeekFirstScroll: Equatable, Sendable {
    private var hasAppeared = false
    private var hasShownLoadedWeek = false

    /// The grid came on screen. True when it should scroll to its first position: the first time only, not on
    /// every return to its tab.
    mutating func appeared(isLoaded: Bool) -> Bool {
        guard !hasAppeared else { return false }
        hasAppeared = true
        hasShownLoadedWeek = isLoaded
        return true
    }

    /// The week on screen was loaded, or a week that is not loaded yet took its place. True when the grid should
    /// scroll to its first position again: once, for the first week that arrives after the grid appeared.
    mutating func loadedChanged(to isLoaded: Bool) -> Bool {
        guard hasAppeared, isLoaded, !hasShownLoadedWeek else { return false }
        hasShownLoadedWeek = true
        return true
    }
}

/// Reads a finished drag on the grid as a move between weeks.
enum WeekSwipe {
    /// Shorter drags are scrolling that drifted sideways.
    static let minimumDistance: CGFloat = 48

    /// +1 for a swipe towards the leading edge (the next week), −1 the other way; nil unless the drag was long
    /// enough and at least twice as wide as it was tall.
    static func weekDelta(for translation: CGSize) -> Int? {
        let horizontal = abs(translation.width)
        guard horizontal >= minimumDistance, horizontal > 2 * abs(translation.height) else { return nil }
        return translation.width < 0 ? 1 : -1
    }
}
