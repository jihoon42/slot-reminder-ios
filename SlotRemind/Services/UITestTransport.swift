#if DEBUG
    import APIClient
    import Foundation
    import HTTPTypes
    import OpenAPIRuntime

    /// How the app runs under `-uiTesting` (docs/app-ios.md §9), read from the launch arguments.
    struct UITestOptions: Equatable, Sendable {
        /// `-uiTestSignedIn`: start as after an earlier login, so `simctl launch` reaches the tabs without anyone
        /// typing a code — there is no way to tap from the command line.
        var startsSignedIn = false

        init(startsSignedIn: Bool = false) {
            self.startsSignedIn = startsSignedIn
        }

        init(arguments: [String]) {
            self.init(startsSignedIn: arguments.contains("-uiTestSignedIn"))
        }
    }

    /// Stands in for the server when the app runs with `-uiTesting` (docs/app-ios.md §9): the smoke test logs in
    /// with the reviewer code and must never touch the network. Any code is accepted. The agenda is `SampleAgenda`
    /// for whatever range is asked for; the demo account has no sync (404, as the real server answers).
    struct UITestTransport: ClientTransport {
        static let sessionToken = "ui-test-session"
        /// 2099-01-01T00:00:00Z.
        static let sessionExpiry = Date(timeIntervalSince1970: 4_070_908_800)

        let options: UITestOptions
        let timeZone: TimeZone
        /// The hour the sample week hangs on, fixed at launch so every week the app loads has the same shape.
        let originHour: Int

        init(options: UITestOptions = UITestOptions(), now: Date = Date(), timeZone: TimeZone = .current) {
            self.options = options
            self.timeZone = timeZone
            originHour = SampleAgenda.originHour(now: now, timeZone: timeZone)
        }

        /// The account every login gets.
        var user: Components.Schemas.User {
            SampleAgenda.user(timeZone: timeZone)
        }

        func send(
            _ request: HTTPRequest,
            body: HTTPBody?,
            baseURL: URL,
            operationID: String
        ) async throws -> (HTTPResponse, HTTPBody?) {
            let components = request.path.flatMap { URLComponents(string: "https://uitest.invalid\($0)") }
            switch (request.method, components?.path ?? "") {
            case (.post, "/auth/demo"), (.post, "/auth/exchange"):
                let session = Components.Schemas.Session(
                    session_token: Self.sessionToken, expires_at: Self.sessionExpiry, user: user)
                return try Self.json(.ok, session)
            case (.get, "/me"):
                return try Self.json(.ok, user)
            case (.get, "/me/agenda"):
                guard
                    let from = Self.date("from", in: components), let to = Self.date("to", in: components), from < to
                else {
                    return try Self.json(.badRequest, Components.Schemas._Error(code: .validation, message: "range"))
                }
                let agenda = SampleAgenda.agenda(
                    from: from, to: to, now: Date(), originHour: originHour, timeZone: timeZone)
                return try Self.json(.ok, agenda)
            case (.post, "/auth/logout"):
                return (HTTPResponse(status: .noContent), nil)
            default:
                return try Self.json(.notFound, Components.Schemas._Error(code: .not_found, message: "not found"))
            }
        }

        /// A query parameter as the client's date transcoder wrote it.
        private static func date(_ name: String, in components: URLComponents?) -> Date? {
            guard let value = components?.queryItems?.first(where: { $0.name == name })?.value else { return nil }
            return try? LenientISO8601DateTranscoder().decode(value)
        }

        private static func json(
            _ status: HTTPResponse.Status, _ value: some Encodable
        ) throws -> (HTTPResponse, HTTPBody?) {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            var response = HTTPResponse(status: status)
            response.headerFields[.contentType] = "application/json"
            return (response, HTTPBody(try encoder.encode(value)))
        }
    }
#endif
