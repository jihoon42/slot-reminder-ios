import Foundation

/// The feed screens' words (docs/app-ios.md §4): what a feed includes, when it was made and last read. Dates go
/// through `FormatStyle`, sentences through the String Catalog.
enum FeedText {
    /// What a feed can carry, in the order the rows show them.
    enum Source: CaseIterable, Sendable {
        case evaluations
        case slots
        case timetable
        case personal

        var name: String {
            switch self {
            case .evaluations:
                String(localized: "Evaluations", comment: "Feed source: the user's evaluations")
            case .slots:
                String(localized: "Open slots", comment: "Feed source: the user's open, unbooked slot windows")
            case .timetable:
                String(localized: "Weekly events", comment: "Feed source: the weekly events of the user's timetables")
            case .personal:
                String(localized: "Events", comment: "Feed source: the user's personal events")
            }
        }

        func isIncluded(in feed: Feed) -> Bool {
            switch self {
            case .evaluations: feed.includesEvaluations
            case .slots: feed.includesSlots
            case .timetable: feed.includesTimetable
            case .personal: feed.includesPersonal
            }
        }
    }

    /// "Evaluations, open slots": the sources a feed carries, as a row's title; "Nothing" for an empty feed.
    static func includes(_ feed: Feed, locale: Locale) -> String {
        let names = Source.allCases.filter { $0.isIncluded(in: feed) }.map(\.name)
        guard !names.isEmpty else {
            return String(localized: "Nothing", comment: "Feed row title for a feed that includes no source")
        }
        return names.formatted(.list(type: .and, width: .narrow).locale(locale))
    }

    /// "Created Oct 7, 2026".
    static func created(_ date: Date, locale: Locale) -> String {
        let day = date.formatted(.dateTime.year().month(.abbreviated).day().locale(locale))
        return String(localized: "Created \(day)", comment: "Feed row: the day the feed was made (a formatted date)")
    }

    /// What the server's answers to `createFeed` mean: no public address for feeds (503), too many feeds (400
    /// naming `feeds`), or the usual.
    static func creationFailure(_ failure: APIFailure) -> String {
        switch failure {
        case .serviceUnavailable:
            String(
                localized: "This server does not provide calendar feeds.",
                comment: "Feed sheet: the server answered 503 — it has no public address for feed URLs")
        case .validation(let details) where details["feeds"] != nil:
            String(
                localized: "You already have 20 feeds. Revoke one first.",
                comment: "Feed sheet: the server's limit on active feeds")
        default:
            failure.message
        }
    }

    /// "Last read 5 minutes ago", or that no calendar app has read it yet.
    static func lastFetched(_ date: Date?, now: Date, locale: Locale) -> String {
        guard let date else {
            return String(
                localized: "Not read by a calendar yet",
                comment: "Feed row: no calendar app has fetched the feed so far")
        }
        let when = WeekStatusText.relative(date, now: now, locale: locale)
        return String(
            localized: "Last read \(when)",
            comment: "Feed row: when a calendar app last fetched the feed, as a relative time (5 minutes ago)")
    }
}
