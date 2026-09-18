import Foundation

/// Build-time values that reach the app through Info.plist from Config/Debug.xcconfig and
/// Config/Release.xcconfig (docs/app-ios.md §6).
enum AppConfiguration {
    enum ConfigurationError: Error, Equatable {
        /// `API_BASE_URL` is absent from Info.plist or empty.
        case missingAPIBaseURL
        /// `API_BASE_URL` is present but is not an absolute http(s) URL with a host (and no query or fragment).
        case invalidAPIBaseURL(String)
    }

    /// The server root every API path is appended to, e.g. `https://api.slotremind.com/v1`.
    static var apiBaseURL: URL {
        get throws {
            try parseAPIBaseURL(Bundle.main.object(forInfoDictionaryKey: "API_BASE_URL") as? String)
        }
    }

    /// `MARKETING_VERSION`, e.g. "0.1.0".
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// `CURRENT_PROJECT_VERSION`, e.g. "1".
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    }

    /// Validates the raw Info.plist string and drops trailing slashes so generated paths append cleanly.
    /// Pure, so the table test in AppConfigurationTests covers it.
    static func parseAPIBaseURL(_ raw: String?) throws -> URL {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { throw ConfigurationError.missingAPIBaseURL }
        // Foundation on iOS 17+ percent-encodes inner whitespace instead of failing; a base URL with a space is a typo.
        guard trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else {
            throw ConfigurationError.invalidAPIBaseURL(trimmed)
        }

        guard
            var components = URLComponents(string: trimmed),
            let scheme = components.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = components.host, !host.isEmpty,
            components.query == nil, components.fragment == nil
        else {
            throw ConfigurationError.invalidAPIBaseURL(trimmed)
        }

        while components.path.hasSuffix("/") {
            components.path.removeLast()
        }
        guard let url = components.url else { throw ConfigurationError.invalidAPIBaseURL(trimmed) }
        return url
    }
}
