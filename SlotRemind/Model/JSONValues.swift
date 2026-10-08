import APIClient
import Foundation

/// Reading the free-form objects of the spec (`additionalProperties: true` — an error's `details`, a
/// notification's `data`) and a push's `userInfo`, whose values the decoder types as it sees fit.
enum JSONValues {
    /// A JSON number that is a whole one, however the decoder typed it (`NSNumber` from a push's `userInfo`
    /// bridges to these too); nil for anything else.
    static func integer(_ value: Any?) -> Int? {
        switch value {
        case let value as Int: value
        case let value as Int64: Int(exactly: value)
        case let value as Double: Int(exactly: value)
        default: nil
        }
    }

    /// An RFC 3339 instant written as a string, as the server puts dates into `data`; nil for anything else.
    static func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        return try? LenientISO8601DateTranscoder().decode(text)
    }
}
