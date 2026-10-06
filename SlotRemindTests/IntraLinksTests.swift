import Foundation
import Testing

@testable import SlotRemind

/// The intra pages the detail sheet opens (docs/app-ios.md §4): fixed hosts, and a project slug that stays one
/// path segment whatever it contains.
@Suite("IntraLinks")
struct IntraLinksTests {
    @Test("the slots page is the one on the profile host")
    func slots() {
        #expect(IntraLinks.slots?.absoluteString == "https://profile.intra.42.fr/slots")
    }

    @Test(
        "a project slug becomes one encoded path segment under /projects/",
        arguments: [
            ("42cursus-philosophers", "https://projects.intra.42.fr/projects/42cursus-philosophers"),
            ("ft_transcendence", "https://projects.intra.42.fr/projects/ft_transcendence"),
            ("c piscine", "https://projects.intra.42.fr/projects/c%20piscine"),
            ("a/b", "https://projects.intra.42.fr/projects/a%2Fb"),
            ("../../oauth", "https://projects.intra.42.fr/projects/..%2F..%2Foauth"),
            ("what?x=1#y", "https://projects.intra.42.fr/projects/what%3Fx=1%23y"),
            ("100%", "https://projects.intra.42.fr/projects/100%25"),
            ("프로젝트", "https://projects.intra.42.fr/projects/%ED%94%84%EB%A1%9C%EC%A0%9D%ED%8A%B8"),
        ]
    )
    func project(slug: String, expected: String) throws {
        let url = try #require(IntraLinks.project(slug: slug))
        #expect(url.absoluteString == expected)
        #expect(url.scheme == "https")
        #expect(url.host() == "projects.intra.42.fr")
        #expect(url.pathComponents.count == 3, "/, projects and the slug: \(url.pathComponents)")
        #expect(url.query() == nil)
        #expect(url.fragment() == nil)
    }

    @Test("a slug that names nothing gives no link", arguments: ["", ".", ".."])
    func noProject(slug: String) {
        #expect(IntraLinks.project(slug: slug) == nil)
    }
}
