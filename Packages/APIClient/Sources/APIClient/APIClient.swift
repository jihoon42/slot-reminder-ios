import Foundation
import OpenAPIRuntime
import OpenAPIURLSession

/// Builds the generated `Client` the way docs/app-ios.md §6 describes:
/// `Client(serverURL:, transport: URLSessionTransport(), middlewares: [AuthMiddleware, UnknownKindMiddleware])`.
public enum APIClientFactory {
    /// Runtime settings every client must share, whatever transport it uses (tests build their own
    /// `Client` with a fake transport and pass this): dates are decoded with or without fractional seconds.
    public static var configuration: Configuration {
        Configuration(dateTranscoder: LenientISO8601DateTranscoder())
    }

    /// - Parameters:
    ///   - baseURL: `API_BASE_URL` from Info.plist, e.g. `https://api.slotremind.com/v1`.
    ///   - token: the session store's current token (nil when signed out).
    ///   - onUnauthorized: what to do when an authenticated call comes back 401 (sign out, when the token it
    ///     carried is still the session's).
    ///   - session: the `URLSession` to send with; tests pass their own.
    public static func make(
        baseURL: URL,
        token: @escaping AuthMiddleware.TokenProvider,
        onUnauthorized: @escaping AuthMiddleware.UnauthorizedHandler,
        session: URLSession = .shared
    ) -> Client {
        Client(
            serverURL: baseURL,
            configuration: configuration,
            transport: URLSessionTransport(configuration: .init(session: session)),
            middlewares: [AuthMiddleware(token: token, onUnauthorized: onUnauthorized), UnknownKindMiddleware()]
        )
    }
}
