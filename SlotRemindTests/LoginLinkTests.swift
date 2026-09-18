import Foundation
import Testing

@testable import SlotRemind

@Suite("LoginLink")
struct LoginLinkTests {
    @Test("the browser opens /auth/login?platform=ios under the API base URL")
    func startURL() throws {
        let base = try #require(URL(string: "https://api.example.com/v1"))
        #expect(LoginLink.start(baseURL: base).absoluteString == "https://api.example.com/v1/auth/login?platform=ios")
    }

    @Test(
        "parses the callback into a code or a login error",
        arguments: [
            ("slotreminder://auth?code=abc123", Result<String, LoginError>.success("abc123")),
            ("SLOTREMINDER://AUTH?code=abc", .success("abc")),
            ("slotreminder://auth?code=abc&error=access_denied", .success("abc")),
            ("slotreminder://auth?error=access_denied", .failure(.accessDenied)),
            ("slotreminder://auth?error=intra_denied", .failure(.intraDenied)),
            ("slotreminder://auth?error=intra_unavailable", .failure(.intraUnavailable)),
            ("slotreminder://auth?error=internal", .failure(.serverFailed)),
            ("slotreminder://auth?error=something_else", .failure(.malformedCallback)),
            ("slotreminder://auth", .failure(.malformedCallback)),
            ("slotreminder://auth?code=", .failure(.malformedCallback)),
            ("slotreminder://other?code=abc", .failure(.malformedCallback)),
            ("https://api.example.com/auth?code=abc", .failure(.malformedCallback)),
        ]
    )
    func parse(text: String, expected: Result<String, LoginError>) throws {
        let url = try #require(URL(string: text))
        #expect(LoginLink.parse(url) == expected)
    }
}
