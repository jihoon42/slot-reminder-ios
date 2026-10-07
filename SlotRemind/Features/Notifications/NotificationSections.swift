import Foundation

/// One day of the notification history.
struct NotificationSection: Identifiable, Equatable, Sendable {
    /// Local midnight of the day in the header.
    let day: Date
    let items: [NotificationItem]

    var id: Date { day }
}

/// The history's content (docs/app-ios.md §4): the notifications grouped by the local day they were due on, newest
/// day first, each day in the order the server gave (newest first).
enum NotificationSections {
    static func make(items: [NotificationItem], timeZone: TimeZone) -> [NotificationSection] {
        var byDay: [Date: [NotificationItem]] = [:]
        var order: [Date] = []
        for item in items {
            let day = TimeRules.startOfDay(item.scheduledFor, in: timeZone)
            if byDay[day] == nil {
                order.append(day)
            }
            byDay[day, default: []].append(item)
        }
        return order.sorted(by: >).map { day in NotificationSection(day: day, items: byDay[day, default: []]) }
    }
}
