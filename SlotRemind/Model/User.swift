import APIClient
import Foundation

/// The language the server renders notifications in — the spec's `Locale` (docs/app-ios.md §8).
enum ServerLocale: String, Codable, Equatable, Sendable, CaseIterable {
    case ko, en, fr, pt
}

/// The signed-in user as the screens see it: `Components.Schemas.User` converted once (docs/app-ios.md §6).
struct User: Codable, Equatable, Sendable {
    /// 42 user id; negative for demo accounts.
    let id: Int64
    let login: String
    let displayName: String?
    let imageURL: URL?
    /// The spec carries only the 42 campus id, not a name.
    let campusID: Int?
    /// IANA zone the server expands timetables and schedules notifications in.
    let timeZoneIdentifier: String
    let locale: ServerLocale
    let isDemo: Bool
    let createdAt: Date

    /// The server's zone as this device knows it; nil for a name it does not.
    var timeZone: TimeZone? { TimeZone(identifier: timeZoneIdentifier) }
}

extension User {
    init(_ schema: Components.Schemas.User) {
        id = schema.id
        login = schema.login
        displayName = schema.display_name.flatMap { $0.isEmpty ? nil : $0 }
        imageURL = schema.image_url.flatMap(URL.init(string:))
        campusID = schema.campus_id
        timeZoneIdentifier = schema.timezone
        locale = ServerLocale(rawValue: schema.locale.rawValue) ?? .en
        isDemo = schema.is_demo
        createdAt = schema.created_at
    }
}
