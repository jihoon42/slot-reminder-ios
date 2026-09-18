import Foundation
import Testing

@testable import SlotRemind

@Suite("AppConfiguration")
struct AppConfigurationTests {
    @Test(
        "accepts absolute http(s) URLs and trims whitespace and trailing slashes",
        arguments: [
            ("https://api.slotremind.com/v1", "https://api.slotremind.com/v1"),
            ("https://api.slotremind.com/v1/", "https://api.slotremind.com/v1"),
            ("https://api.slotremind.com/v1//", "https://api.slotremind.com/v1"),
            ("https://api.slotremind.com", "https://api.slotremind.com"),
            ("http://localhost:8080/v1", "http://localhost:8080/v1"),
            ("  https://api.slotremind.com/v1\n", "https://api.slotremind.com/v1"),
            ("HTTPS://api.slotremind.com/v1", "HTTPS://api.slotremind.com/v1"),
        ]
    )
    func acceptsValidBaseURLs(raw: String, expected: String) throws {
        #expect(try AppConfiguration.parseAPIBaseURL(raw).absoluteString == expected)
    }

    @Test(
        "rejects relative, non-http and query-carrying values",
        arguments: [
            "api.slotremind.com/v1",
            "/v1",
            "ftp://api.slotremind.com/v1",
            "https:///v1",
            "https://api.slotremind.com/v1?debug=1",
            "https://api.slotremind.com/v1#top",
            "https://api.slotremind.com/v1 extra",
        ]
    )
    func rejectsInvalidBaseURLs(raw: String) {
        #expect(throws: AppConfiguration.ConfigurationError.invalidAPIBaseURL(raw)) {
            try AppConfiguration.parseAPIBaseURL(raw)
        }
    }

    @Test("treats nil, empty and whitespace-only values as missing", arguments: [nil, "", "   ", "\n"])
    func rejectsMissingValue(raw: String?) {
        #expect(throws: AppConfiguration.ConfigurationError.missingAPIBaseURL) {
            try AppConfiguration.parseAPIBaseURL(raw)
        }
    }

    /// The xcconfig → Info.plist wiring: Config/Debug.xcconfig sets API_BASE_URL and project.yml copies it in.
    @Test("the app bundle carries the production server URL")
    func bundleCarriesTheServerURL() throws {
        let url = try AppConfiguration.apiBaseURL
        #expect(url.scheme == "https")
        #expect(url.host() == "api.slotremind.com")
        #expect(url.path() == "/v1")
    }
}
