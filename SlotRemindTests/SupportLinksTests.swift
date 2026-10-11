import Foundation
import Testing

@testable import SlotRemind

/// The pages the Settings tab links to are the ones App Store Connect carries (docs/release.md §2).
@Suite("SupportLinks")
struct SupportLinksTests {
    static let pages: [(URL, String)] = [
        (SupportLinks.privacyPolicy, "https://api.slotremind.com/privacy"),
        (SupportLinks.support, "https://api.slotremind.com/support"),
    ]

    @Test("the privacy policy and the support page are the server's, over https", arguments: pages)
    func page(url: URL, expected: String) {
        #expect(url.absoluteString == expected)
    }
}
