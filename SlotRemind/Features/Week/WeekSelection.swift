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

    func todayAction(current: Date) -> TodayAction {
        showsCurrentWeek(current: current) ? .scrollToNow : .showCurrentWeek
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
