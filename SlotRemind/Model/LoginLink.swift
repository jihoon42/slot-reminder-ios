import Foundation

/// The two URLs of the login round trip (docs/app-ios.md §2): the page the in-app browser opens and the
/// `slotreminder://auth` link the server sends the browser back to.
enum LoginLink {
    static let scheme = "slotreminder"
    static let host = "auth"

    /// `GET /auth/login?platform=ios`, relative to `API_BASE_URL`.
    static func start(baseURL: URL) -> URL {
        baseURL
            .appending(path: "auth/login")
            .appending(queryItems: [URLQueryItem(name: "platform", value: "ios")])
    }

    /// `slotreminder://auth?code=<one-time code>` on success, `slotreminder://auth?error=<code>` on failure.
    static func parse(_ url: URL) -> Result<String, LoginError> {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == scheme,
            components.host?.lowercased() == host
        else {
            return .failure(.malformedCallback)
        }
        let items = components.queryItems ?? []
        if let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty {
            return .success(code)
        }
        if let error = items.first(where: { $0.name == "error" })?.value {
            return .failure(LoginError(callbackErrorCode: error) ?? .malformedCallback)
        }
        return .failure(.malformedCallback)
    }
}
