import Foundation
import OpenAPIRuntime

/// RFC 3339 in both directions, tolerant of fractional seconds.
///
/// The server (Go, `time.Time`) writes `2026-09-18T11:33:20.123456Z` when the value has sub-second
/// precision and `2026-09-18T11:33:20Z` when it does not. `ISO8601DateFormatter` accepts only one of
/// the two per configuration, so decoding tries the fractional form first and the plain form second.
/// Encoding never writes fractions; the server parses RFC 3339 with or without them.
public struct LenientISO8601DateTranscoder: DateTranscoder, Sendable {
    public init() {}

    public func encode(_ date: Date) throws -> String {
        Self.formatter(fractional: false).string(from: date)
    }

    public func decode(_ dateString: String) throws -> Date {
        if let date = Self.formatter(fractional: true).date(from: dateString) {
            return date
        }
        if let date = Self.formatter(fractional: false).date(from: dateString) {
            return date
        }
        throw DecodingError.dataCorrupted(
            .init(codingPath: [], debugDescription: "Expected an RFC 3339 date-time string.")
        )
    }

    /// `ISO8601DateFormatter` is not documented as thread-safe, so a fresh one is made per call.
    private static func formatter(fractional: Bool) -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions =
            fractional ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return formatter
    }
}
