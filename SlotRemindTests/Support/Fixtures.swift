import APIClient
import Foundation

/// Server responses in `SlotRemindTests/Fixtures/*.json`. Hand-written from the spec for now; captures of
/// real responses replace them once there are some (tokens and codes stripped, CLAUDE.md).
enum Fixtures {
    enum Failure: Error {
        case missing(String)
    }

    private final class Anchor {}

    /// A fixture as one of the generated types: dates are RFC 3339 strings, with or without fractional seconds,
    /// as the app's client reads them.
    static func decode<Value: Decodable>(_ type: Value.Type, from name: String) throws -> Value {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try LenientISO8601DateTranscoder().decode(text)
        }
        return try decoder.decode(type, from: try data(name))
    }

    static func data(_ name: String) throws -> Data {
        let bundle = Bundle(for: Anchor.self)
        guard
            let url = bundle.url(forResource: name, withExtension: "json")
                ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
        else {
            throw Failure.missing(name)
        }
        return try Data(contentsOf: url)
    }
}

/// Holds whoever waits on it until it is opened: for a test that keeps a browser up while something else happens.
actor Latch {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func open() {
        isOpen = true
        for continuation in waiting {
            continuation.resume()
        }
        waiting = []
    }

    func wait() async {
        if !isOpen {
            await withCheckedContinuation { waiting.append($0) }
        }
    }
}

/// Polls `condition` until it holds or `timeout` passes, for state that arrives through a stream.
@MainActor
func eventually(timeout: Duration = .seconds(2), _ condition: () -> Bool) async -> Bool {
    let clock = ContinuousClock()
    let deadline = clock.now + timeout
    while clock.now < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}
