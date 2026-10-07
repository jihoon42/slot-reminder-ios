import Foundation

/// Reading the free-form objects of the spec (`additionalProperties: true` — an error's `details`, a
/// notification's `data`), whose values the decoder types as it sees fit.
enum JSONValues {
    /// A JSON number that is a whole one, however the decoder typed it; nil for anything else.
    static func integer(_ value: (any Sendable)?) -> Int? {
        switch value {
        case let value as Int: value
        case let value as Int64: Int(exactly: value)
        case let value as Double: Int(exactly: value)
        default: nil
        }
    }
}
