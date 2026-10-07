import APIClient
import Foundation

/// An ICS feed the user made (docs/app-ios.md §4): `Components.Schemas.Feed` converted once. The server keeps only a
/// hash of its URL, so a feed on hand has none — the URL exists in `FeedCreated`, the moment it is made, and never
/// again.
struct Feed: Equatable, Hashable, Sendable, Identifiable {
    let id: Int64
    let createdAt: Date
    /// When a calendar app last read it; nil until one has.
    let lastFetchedAt: Date?
    let includesEvaluations: Bool
    let includesSlots: Bool
    let includesTimetable: Bool
    let includesPersonal: Bool
}

/// What a new feed carries (the spec's defaults: evaluations and open slots).
struct FeedInput: Equatable, Hashable, Sendable {
    var includeEvaluations = true
    var includeSlots = true
    var includeTimetable = false
    var includePersonal = false

    /// A feed of nothing is not refused by the server, but there is no point in making one.
    var includesSomething: Bool {
        includeEvaluations || includeSlots || includeTimetable || includePersonal
    }
}

/// `createFeed`'s answer: the feed, and its secret URL — shown once.
struct FeedCreated: Equatable, Hashable, Sendable {
    let feed: Feed
    let url: URL
}

/// The URL as a calendar app takes it.
enum FeedLinks {
    /// `https://…/feeds/<token>.ics` as `webcal://…/feeds/<token>.ics`: opened, iOS offers to subscribe the
    /// Calendar app to it (docs/app-ios.md §4). nil for a URL that is not http(s).
    static func webcal(from url: URL) -> URL? {
        guard
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            let scheme = components.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else {
            return nil
        }
        components.scheme = "webcal"
        return components.url
    }
}

// MARK: - From and to the generated schemas

extension Feed {
    init(_ schema: Components.Schemas.Feed) {
        id = schema.value2.id
        createdAt = schema.value2.created_at
        lastFetchedAt = schema.value2.last_fetched_at
        // The server always says; the spec's defaults stand in for a client that would not.
        includesEvaluations = schema.value1.include_evaluations ?? true
        includesSlots = schema.value1.include_slots ?? true
        includesTimetable = schema.value1.include_timetable ?? false
        includesPersonal = schema.value1.include_personal ?? false
    }
}

extension Components.Schemas.FeedInput {
    init(_ input: FeedInput) {
        self.init(
            include_evaluations: input.includeEvaluations, include_slots: input.includeSlots,
            include_timetable: input.includeTimetable, include_personal: input.includePersonal)
    }
}

extension FeedCreated {
    /// nil when the URL the server sent is not one — not a state the user can act on; the store reports it.
    init?(_ schema: Components.Schemas.FeedCreated) {
        guard let url = URL(string: schema.url) else { return nil }
        feed = Feed(schema.feed)
        self.url = url
    }
}
