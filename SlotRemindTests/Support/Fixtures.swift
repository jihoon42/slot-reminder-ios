import Foundation

/// Server responses in `SlotRemindTests/Fixtures/*.json`. Hand-written from the spec for now; captures of
/// real responses replace them once there are some (tokens and codes stripped, CLAUDE.md).
enum Fixtures {
    enum Failure: Error {
        case missing(String)
    }

    private final class Anchor {}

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
