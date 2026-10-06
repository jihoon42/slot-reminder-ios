#if DEBUG
    import APIClient
    import Foundation
    import HTTPTypes
    import OpenAPIRuntime
    import os

    /// How the app runs under `-uiTesting` (docs/app-ios.md §9), read from the launch arguments.
    struct UITestOptions: Equatable, Sendable {
        /// What the fake server does to the account of a 42 login (`-uiTestScenario <name>`): the states the Week
        /// tab's status line and banners exist for, which nothing else can produce without a real server.
        enum Scenario: String, Equatable, Sendable, CaseIterable {
            /// The 42 sync is paused: asking for one is refused with 409 and its status says `token_invalid`.
            case paused
            /// The account's zone on the server is not the device's, and at another offset.
            case timeZone = "timezone"
            /// The server answers the first agenda and cannot be reached after that.
            case offline
        }

        /// `-uiTestSignedIn`: start as after an earlier 42 login, so `simctl launch` reaches the tabs without anyone
        /// tapping through a login — there is no way to tap from the command line.
        var startsSignedIn = false
        var scenario: Scenario?

        init(startsSignedIn: Bool = false, scenario: Scenario? = nil) {
            self.startsSignedIn = startsSignedIn
            self.scenario = scenario
        }

        init(arguments: [String]) {
            let name = arguments.firstIndex(of: "-uiTestScenario")
                .flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            self.init(
                startsSignedIn: arguments.contains("-uiTestSignedIn"), scenario: name.flatMap(Scenario.init(rawValue:)))
        }
    }

    /// Stands in for the server when the app runs with `-uiTesting` (docs/app-ios.md §9): the smoke test logs in
    /// with the reviewer code and must never touch the network. Any code is accepted.
    ///
    /// It knows two accounts, told apart by the session token a request carries. The reviewer login gives the demo
    /// account: no sync (404, as the real server answers) and no sync time. A 42 login — `-uiTestSignedIn` starts
    /// with its session — gives a regular student whose data is synced, and it is this account the scenarios act
    /// on. The agenda is `SampleAgenda` for whatever range is asked for.
    struct UITestTransport: ClientTransport {
        /// The session of a 42 login: what `-uiTestSignedIn` starts with and what a code exchange gives.
        static let sessionToken = "ui-test-session"
        /// The session of the reviewer login.
        static let demoSessionToken = "ui-test-demo-session"
        /// 2099-01-01T00:00:00Z.
        static let sessionExpiry = Date(timeIntervalSince1970: 4_070_908_800)
        /// How long ago the student's 42 data was read; two days when the sync is paused.
        static let lastSyncAge: TimeInterval = 120
        static let pausedLastSyncAge: TimeInterval = 2 * 86_400

        let options: UITestOptions
        let timeZone: TimeZone
        /// The hour the sample week hangs on, fixed at launch so every week the app loads has the same shape.
        let originHour: Int
        /// The student's zone on the server at launch: the device's, or another one in the time zone scenario.
        let studentZoneIdentifier: String
        private let state = OSAllocatedUnfairLock(initialState: State())

        /// What changes while the app runs.
        private struct State: Sendable {
            /// The zone `updateMe` gave the student.
            var studentZoneIdentifier: String?
            var agendasServed = 0
        }

        init(options: UITestOptions = UITestOptions(), now: Date = Date(), timeZone: TimeZone = .current) {
            self.options = options
            self.timeZone = timeZone
            originHour = SampleAgenda.originHour(now: now, timeZone: timeZone)
            studentZoneIdentifier =
                options.scenario == .timeZone ? Self.zone(awayFrom: timeZone, now: now) : timeZone.identifier
        }

        /// The demo account of the reviewer login.
        var demoUser: Components.Schemas.User {
            SampleAgenda.user(timeZone: timeZone)
        }

        /// The account of a 42 login, in the zone the scenario or a later `updateMe` gave it.
        var student: Components.Schemas.User {
            let identifier = state.withLock { $0.studentZoneIdentifier } ?? studentZoneIdentifier
            return SampleAgenda.student(timeZoneIdentifier: identifier)
        }

        /// A zone that is at another offset from UTC than `zone` right now.
        static func zone(awayFrom zone: TimeZone, now: Date) -> String {
            let offset = zone.secondsFromGMT(for: now)
            let candidates = ["Europe/Paris", "Asia/Seoul", "America/New_York"]
            return candidates.first { TimeZone(identifier: $0)?.secondsFromGMT(for: now) != offset } ?? "UTC"
        }

        func send(
            _ request: HTTPRequest,
            body: HTTPBody?,
            baseURL: URL,
            operationID: String
        ) async throws -> (HTTPResponse, HTTPBody?) {
            let components = request.path.flatMap { URLComponents(string: "https://uitest.invalid\($0)") }
            let isDemo = request.headerFields[.authorization] == "Bearer \(Self.demoSessionToken)"
            // Once the offline scenario has served its one agenda, nothing answers any more.
            if options.scenario == .offline, !isDemo, state.withLock({ $0.agendasServed }) > 0 {
                throw URLError(.notConnectedToInternet)
            }
            switch (request.method, components?.path ?? "") {
            case (.post, "/auth/demo"):
                let session = Components.Schemas.Session(
                    session_token: Self.demoSessionToken, expires_at: Self.sessionExpiry, user: demoUser)
                return try Self.json(.ok, session)
            case (.post, "/auth/exchange"):
                let session = Components.Schemas.Session(
                    session_token: Self.sessionToken, expires_at: Self.sessionExpiry, user: student)
                return try Self.json(.ok, session)
            case (.get, "/me"):
                return try Self.json(.ok, isDemo ? demoUser : student)
            case (.patch, "/me") where !isDemo:
                return try await updateStudent(body)
            case (.post, "/me/sync") where !isDemo, (.get, "/me/sync") where !isDemo:
                return try syncStatus(isRequest: request.method == .post)
            case (.get, "/me/agenda"):
                guard
                    let from = Self.date("from", in: components), let to = Self.date("to", in: components), from < to
                else {
                    return try Self.json(.badRequest, Components.Schemas._Error(code: .validation, message: "range"))
                }
                let now = Date()
                let agenda = SampleAgenda.agenda(
                    from: from, to: to, now: now, originHour: originHour, timeZone: timeZone,
                    login: isDemo ? SampleAgenda.demoLogin : SampleAgenda.studentLogin,
                    lastSyncAt: isDemo ? nil : now.addingTimeInterval(-lastSyncAge))
                state.withLock { $0.agendasServed += 1 }
                return try Self.json(.ok, agenda)
            case (.post, "/auth/logout"):
                return (HTTPResponse(status: .noContent), nil)
            default:
                return try Self.json(.notFound, Components.Schemas._Error(code: .not_found, message: "not found"))
            }
        }

        private var lastSyncAge: TimeInterval {
            options.scenario == .paused ? Self.pausedLastSyncAge : Self.lastSyncAge
        }

        /// `getSyncStatus` and `requestSync` for the student: paused in that scenario, otherwise a sync that ran two
        /// minutes ago — so a request is answered `requested: false`, as the real server does within a minute.
        private func syncStatus(isRequest: Bool) throws -> (HTTPResponse, HTTPBody?) {
            let now = Date()
            let isPaused = options.scenario == .paused
            if isPaused, isRequest {
                return try Self.json(
                    .conflict, Components.Schemas._Error(code: .sync_paused, message: "sync is paused"))
            }
            let status = Components.Schemas.SyncStatus(
                last_success_at: now.addingTimeInterval(-lastSyncAge), next_sync_at: now.addingTimeInterval(600),
                consecutive_failures: isPaused ? 3 : 0, paused_reason: isPaused ? .token_invalid : nil,
                requested: false)
            return try Self.json(isRequest ? .accepted : .ok, status)
        }

        /// `updateMe`: a zone this system knows becomes the student's; anything else is a 400, as on the server.
        private func updateStudent(_ body: HTTPBody?) async throws -> (HTTPResponse, HTTPBody?) {
            typealias Payload = Operations.updateMe.Input.Body.jsonPayload
            var payload: Payload?
            if let body {
                payload = try JSONDecoder().decode(Payload.self, from: try await Data(collecting: body, upTo: 1 << 16))
            }
            if let identifier = payload?.timezone {
                guard TimeZone(identifier: identifier) != nil else {
                    return try Self.json(.badRequest, Components.Schemas._Error(code: .validation, message: "timezone"))
                }
                state.withLock { $0.studentZoneIdentifier = identifier }
            }
            return try Self.json(.ok, student)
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
