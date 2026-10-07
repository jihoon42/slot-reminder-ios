import APIClient
import Foundation

/// What `createEvent` and `updateEvent` take (docs/app-ios.md §4, §6): always the whole event. The server's PATCH
/// replaces every field — it reads a missing `all_day` as false and a missing text or colour as null — so nothing
/// is ever left out on purpose.
struct PersonalEventInput: Equatable, Sendable {
    var title: String
    var startsAt: Date
    var endsAt: Date
    /// When true, both bounds are midnights in the zone the server keeps for the user (`User.timeZoneIdentifier`,
    /// data-model.md §3.3); the server refuses anything else with a 400 on `all_day`.
    var isAllDay: Bool
    var location: String?
    var memo: String?
    /// `#RRGGBB`; nil for the default outline.
    var color: String?
}

extension Components.Schemas.PersonalEventInput {
    init(_ input: PersonalEventInput) {
        self.init(
            title: input.title, starts_at: input.startsAt, ends_at: input.endsAt, all_day: input.isAllDay,
            location: input.location, memo: input.memo, color: input.color)
    }
}
