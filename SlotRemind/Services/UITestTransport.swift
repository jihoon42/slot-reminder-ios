#if DEBUG
    import Foundation
    import HTTPTypes
    import OpenAPIRuntime

    /// Stands in for the server when the app runs with `-uiTesting` (docs/app-ios.md §9): the smoke test logs in
    /// with the reviewer code and must never touch the network. Any code is accepted.
    struct UITestTransport: ClientTransport {
        func send(
            _ request: HTTPRequest,
            body: HTTPBody?,
            baseURL: URL,
            operationID: String
        ) async throws -> (HTTPResponse, HTTPBody?) {
            switch (request.method, request.path) {
            case (.post, "/auth/demo"), (.post, "/auth/exchange"):
                return Self.json(status: .ok, Self.session)
            case (.get, "/me"):
                return Self.json(status: .ok, Self.user)
            case (.post, "/auth/logout"):
                return (HTTPResponse(status: .noContent), nil)
            default:
                return Self.json(status: .notFound, #"{"code":"not_found","message":"not found"}"#)
            }
        }

        private static func json(status: HTTPResponse.Status, _ text: String) -> (HTTPResponse, HTTPBody?) {
            var response = HTTPResponse(status: status)
            response.headerFields[.contentType] = "application/json"
            return (response, HTTPBody(text))
        }

        private static let user = """
            {"id":-1,"login":"demo","display_name":"Demo Student","campus_id":78,"timezone":"Asia/Seoul",\
            "locale":"en","is_demo":true,"created_at":"2026-09-01T00:00:00Z"}
            """
        private static let session = """
            {"session_token":"ui-test-session","expires_at":"2099-01-01T00:00:00Z","user":\(user)}
            """
    }
#endif
