import Foundation

/// One day of the Upcoming list.
struct UpcomingSection: Identifiable, Equatable, Sendable {
    /// Local midnight of the day in the header.
    let day: Date
    let items: [AgendaItem]

    var id: Date { day }
}

/// The Upcoming tab's content (docs/app-ios.md §4): evaluations, slot windows and personal events from now through
/// the next 14 days, grouped by local day. Classes are routine and stay in the week view; cancelled evaluations and
/// anything already over are left out; something under way sits under today — a slot window as the part of it
/// that can still be booked (`AgendaItem.remaining`), and not at all once that is nothing.
enum UpcomingSections {
    static let horizonDays = 14

    static func make(items: [AgendaItem], now: Date, timeZone: TimeZone) -> [UpcomingSection] {
        let today = TimeRules.startOfDay(now, in: timeZone)
        let horizon = TimeRules.day(today, offsetBy: horizonDays, in: timeZone)

        var seen = Set<String>()
        var byDay: [Date: [AgendaItem]] = [:]
        let items = AgendaItem.remaining(items, after: now, in: timeZone)
        for item in items where seen.insert(item.id).inserted && includes(item, now: now, horizon: horizon) {
            let day = max(TimeRules.startOfDay(item.startsAt, in: timeZone), today)
            byDay[day, default: []].append(item)
        }
        return byDay.keys.sorted().map { day in
            UpcomingSection(day: day, items: byDay[day, default: []].sorted(by: ordered))
        }
    }

    /// Not a class, not cancelled, not over, and starting before the horizon.
    static func includes(_ item: AgendaItem, now: Date, horizon: Date) -> Bool {
        switch item {
        case .classOccurrence:
            return false
        case .evaluation(let evaluation) where evaluation.status == .cancelled:
            return false
        case .evaluation, .event, .slotWindow:
            return item.endsAt > now && item.startsAt < horizon
        }
    }

    /// The server's order: start time, then kind (event, evaluation, slot window), then id.
    private static func ordered(_ lhs: AgendaItem, _ rhs: AgendaItem) -> Bool {
        if lhs.startsAt != rhs.startsAt { return lhs.startsAt < rhs.startsAt }
        if rank(lhs.kind) != rank(rhs.kind) { return rank(lhs.kind) < rank(rhs.kind) }
        return lhs.id < rhs.id
    }

    private static func rank(_ kind: AgendaItem.Kind) -> Int {
        switch kind {
        case .classOccurrence: 0
        case .event: 1
        case .evaluation: 2
        case .slotWindow: 3
        }
    }
}
