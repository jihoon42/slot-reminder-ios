#if DEBUG
    import Foundation
    import HTTPTypes
    import OpenAPIRuntime

    /// Stands in for the server when the app runs with `-uiTesting` (docs/app-ios.md §9): the smoke test logs in
    /// with the reviewer code and must never touch the network. Any code is accepted. The agenda is laid out
    /// relative to the current time so the Upcoming tab always has rows; the demo account has no sync (404, as
    /// the real server answers).
    struct UITestTransport: ClientTransport {
        func send(
            _ request: HTTPRequest,
            body: HTTPBody?,
            baseURL: URL,
            operationID: String
        ) async throws -> (HTTPResponse, HTTPBody?) {
            let path = request.path?.split(separator: "?").first.map(String.init) ?? ""
            switch (request.method, path) {
            case (.post, "/auth/demo"), (.post, "/auth/exchange"):
                return Self.json(status: .ok, Self.session)
            case (.get, "/me"):
                return Self.json(status: .ok, Self.user)
            case (.get, "/me/agenda"):
                return Self.json(status: .ok, Self.agenda(now: Date()))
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

        /// A class tomorrow-ish, an open slot window the day after, a dentist appointment, an evaluation in two days.
        private static func agenda(now: Date) -> String {
            let formatter = ISO8601DateFormatter()
            func at(_ hours: Double) -> String {
                formatter.string(from: now.addingTimeInterval(hours * 3600))
            }
            return """
                {"from":"\(at(-72))","to":"\(at(600))","generated_at":"\(at(0))","items":[\
                {"type":"class","item_id":1,"timetable_id":1,"title":"Operating systems","color":"#C9E6F8",\
                "location":"B101","starts_at":"\(at(20))","ends_at":"\(at(21.5))"},\
                {"type":"slot_window","begin_at":"\(at(26))","end_at":"\(at(27))","chunk_count":4,"conflicts":[]},\
                {"type":"event","id":1,"title":"Dentist","starts_at":"\(at(30))","ends_at":"\(at(31))","all_day":false},\
                {"type":"evaluation","id":1,"role":"corrected","status":"scheduled","begin_at":"\(at(50))",\
                "end_at":"\(at(50.5))","duration_seconds":1800,\
                "project":{"id":1327,"name":"Philosophers","slug":"philosophers"},\
                "team":{"id":1,"name":"demo's group"},"corrected_logins":["demo"],"conflicts":[]}\
                ]}
                """
        }
    }
#endif
