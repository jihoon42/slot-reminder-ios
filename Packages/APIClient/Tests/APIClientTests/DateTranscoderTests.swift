import Foundation
import Testing

@testable import APIClient

@Suite("LenientISO8601DateTranscoder")
struct DateTranscoderTests {
    /// Seconds since 1970 for 2026-09-18T11:33:20Z, the plain form the server sends when nanoseconds are zero.
    private static let base: TimeInterval = 1_789_731_200

    @Test(
        "decodes RFC 3339 with and without fractional seconds and with an offset",
        arguments: [
            ("2026-09-18T11:33:20Z", base),
            ("2026-09-18T11:33:20.5Z", base + 0.5),
            ("2026-09-18T11:33:20.123Z", base + 0.123),
            ("2026-09-18T11:33:20.123456Z", base + 0.123),
            ("2026-09-18T20:33:20+09:00", base),
            ("2026-09-18T20:33:20.25+09:00", base + 0.25),
        ]
    )
    func decodes(text: String, expected: TimeInterval) throws {
        let date = try LenientISO8601DateTranscoder().decode(text)
        #expect(abs(date.timeIntervalSince1970 - expected) < 0.001)
    }

    @Test("rejects strings that are not RFC 3339", arguments: ["", "2026-09-18", "18/09/2026 11:33", "1789731200"])
    func rejects(text: String) {
        #expect(throws: DecodingError.self) {
            try LenientISO8601DateTranscoder().decode(text)
        }
    }

    @Test("encodes UTC without fractional seconds and round-trips")
    func encodes() throws {
        let transcoder = LenientISO8601DateTranscoder()
        let text = try transcoder.encode(Date(timeIntervalSince1970: Self.base + 0.7))
        #expect(text == "2026-09-18T11:33:20Z")
        #expect(try transcoder.decode(text) == Date(timeIntervalSince1970: Self.base))
    }
}
