import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Attaches the session's bearer token to every request and turns a 401 into one signal for the
/// session store (docs/app-ios.md §5.1): the handler runs with the token the request carried, then
/// `SessionExpiredError` is thrown so no screen has to look at 401 responses itself. The handler gets the token
/// so that a 401 on a request sent with a session that has since been replaced — signing in to 42 again revokes
/// the old one — can be told from the current session expiring.
///
/// A 401 on a call made *without* a token (`exchangeLoginCode`, `demoLogin` with a bad code) is not an
/// expired session; it is returned to the caller as the documented response. The operations the spec marks
/// `security: []` are always sent without one, signed in or not: logging in to 42 again while a session is in
/// use exchanges a new code, and a rejected code must not end that session.
public struct AuthMiddleware: ClientMiddleware {
    /// The operations of `openapi.yaml` with `security: []`.
    public static let publicOperations: Set<String> = [
        "getHealth", "startLogin", "finishLogin", "exchangeLoginCode", "demoLogin", "getFeedCalendar",
    ]

    /// Returns the current session token, or nil when signed out. Called on every request.
    public typealias TokenProvider = @Sendable () async -> String?
    /// Runs once per 401 that arrived on an authenticated request, with the token that request was sent with,
    /// before the error is thrown.
    public typealias UnauthorizedHandler = @Sendable (_ token: String) async -> Void

    private let token: TokenProvider
    private let onUnauthorized: UnauthorizedHandler

    public init(token: @escaping TokenProvider, onUnauthorized: @escaping UnauthorizedHandler) {
        self.token = token
        self.onUnauthorized = onUnauthorized
    }

    public func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var request = request
        let isPublic = Self.publicOperations.contains(operationID)
        let token = isPublic ? nil : await token().flatMap { $0.isEmpty ? nil : $0 }
        if let token {
            request.headerFields[.authorization] = "Bearer \(token)"
        }

        let (response, responseBody) = try await next(request, body, baseURL)

        if response.status == .unauthorized, let token {
            await onUnauthorized(token)
            throw SessionExpiredError()
        }
        return (response, responseBody)
    }
}

/// Thrown by `AuthMiddleware` in place of a 401 on an authenticated request.
/// Deliberately carries nothing: no token, no code, no server message (CLAUDE.md).
public struct SessionExpiredError: Error, Equatable, Sendable, CustomStringConvertible {
    public init() {}

    public var description: String { "The session has expired." }
}
