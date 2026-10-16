import Foundation
import Testing

@testable import SlotRemind

/// The version the server reads off a device's `app_version` (docs/app-ios.md §5.3): the same parsing as
/// `notify/versions.go`, the mark the exam notices need, and that this build is past it.
@Suite("AppVersion")
struct AppVersionTests {
    static let versionsCases: [(String, AppVersion?)] = [
        ("1.1.0 (1)", AppVersion(major: 1, minor: 1, patch: 0)),
        ("1.0.0 (9)", AppVersion(major: 1, minor: 0, patch: 0)),
        ("1.10", AppVersion(major: 1, minor: 10, patch: 0)), ("2", AppVersion(major: 2, minor: 0, patch: 0)),
        (" 1.1.0 ", AppVersion(major: 1, minor: 1, patch: 0)),
        ("1.1.0.5", AppVersion(major: 1, minor: 1, patch: 0)),
        ("", nil), ("beta", nil), ("1..2", nil), (".1", nil), ("1.", nil), ("v1.1.0", nil),
    ]

    @Test(
        "the version the server reads off app_version: the leading dotted number, compared part by part",
        arguments: versionsCases
    )
    func versions(text: String, expected: AppVersion?) {
        #expect(AppVersion(text) == expected)
    }

    @Test("1.1.0 is the first version that knows the exam kinds; older ones are below it")
    func versionOrder() {
        #expect(AppVersion(major: 1, minor: 1, patch: 0) >= AppVersion.examNotices)
        #expect(AppVersion(major: 1, minor: 1, patch: 1) > AppVersion.examNotices)
        #expect(AppVersion(major: 1, minor: 2, patch: 0) > AppVersion.examNotices)
        #expect(AppVersion(major: 2, minor: 0, patch: 0) > AppVersion.examNotices)
        #expect(AppVersion(major: 1, minor: 0, patch: 9) < AppVersion.examNotices)
        #expect(AppVersion(major: 0, minor: 9, patch: 0) < AppVersion.examNotices)
    }

    /// The build settings reach the bundle: this build reports a version the server plans exam notices for.
    @Test("the bundle's version is 1.1.0 or later, and the device report carries it")
    func bundleVersion() throws {
        let version = try #require(AppVersion(AppConfiguration.version))
        #expect(version >= AppVersion.examNotices, "MARKETING_VERSION is \(AppConfiguration.version)")
        let reported = DeviceDescription.current().appVersion
        #expect(reported.hasPrefix("\(AppConfiguration.version) ("), "\(reported)")
        #expect(try #require(AppVersion(reported)) >= AppVersion.examNotices, "\(reported)")
    }
}
