import Foundation

/// The app's version as the server reads it off a device's `app_version` (docs/app-ios.md §5.3): the leading
/// dotted number of "1.1.0 (1)", compared part by part. The server plans the exam notification kinds only for
/// accounts whose recent installs all report 1.1.0 or later (`notify/versions.go`), so this is the same parsing,
/// and a test holds the bundle's version to it.
struct AppVersion: Equatable, Comparable, Sendable {
    /// The first app version that knows the exam notification kinds.
    static let examNotices = AppVersion(major: 1, minor: 1, patch: 0)

    let major: Int
    let minor: Int
    let patch: Int

    init(major: Int, minor: Int, patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    /// The leading digits and dots of `text` ("1.1.0 (3)", "1.10", "2"), missing parts as 0; nil when there is no
    /// number to read, or a part between dots is not one ("1..2", ".1"), as on the server.
    init?(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let leading = trimmed.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
        guard !leading.isEmpty else { return nil }
        let parts = leading.split(separator: ".", omittingEmptySubsequences: false)
        var numbers: [Int] = []
        for part in parts.prefix(3) {
            guard let number = Int(part) else { return nil }
            numbers.append(number)
        }
        self.init(
            major: numbers[0], minor: numbers.count > 1 ? numbers[1] : 0, patch: numbers.count > 2 ? numbers[2] : 0)
    }

    static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }
}
