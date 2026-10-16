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
        /// `-uiTestPushPrompt`: make the one-time offer to turn notifications on (the smoke test answers it).
        /// Without it the fake install counts as asked, so that nothing covers a screenshot.
        var showsPushPrompt = false
        /// `-uiTestOpenPush <kind>`: start as if a notification of that kind (`eval_reminder`, `slot_reminder`, …)
        /// had been tapped — the payload points at what the fake server has (`UITestTransport.pushNotice`).
        var openPush: String?

        init(
            startsSignedIn: Bool = false, scenario: Scenario? = nil, showsPushPrompt: Bool = false,
            openPush: String? = nil
        ) {
            self.startsSignedIn = startsSignedIn
            self.scenario = scenario
            self.showsPushPrompt = showsPushPrompt
            self.openPush = openPush
        }

        init(arguments: [String]) {
            func value(after flag: String) -> String? {
                arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
            }
            self.init(
                startsSignedIn: arguments.contains("-uiTestSignedIn"),
                scenario: value(after: "-uiTestScenario").flatMap(Scenario.init(rawValue:)),
                showsPushPrompt: arguments.contains("-uiTestPushPrompt"), openPush: value(after: "-uiTestOpenPush"))
        }
    }

    /// Stands in for the server when the app runs with `-uiTesting` (docs/app-ios.md §9): the smoke test logs in
    /// with the reviewer code and must never touch the network. Any code is accepted.
    ///
    /// It knows two accounts, told apart by the session token a request carries. The reviewer login gives the demo
    /// account: no sync (404, as the real server answers) and no sync time. A 42 login — `-uiTestSignedIn` starts
    /// with its session — gives a regular student whose data is synced, and it is this account the scenarios act
    /// on. The agenda is `SampleAgenda` for whatever range is asked for.
    ///
    /// Each account has timetable sets, `SampleTimetables` to begin with, that the timetable operations read and
    /// write in memory under the server's rules (`FakeTimetableServer`): a cell that overlaps another of its set is
    /// a 409 that names it. The agenda's classes are expanded from those sets, so what the Timetable tab changes is
    /// what the grid shows next. Its events, the sample week's to begin with, live in memory the same way
    /// (`FakeEventServer`): the event operations write them under the server's rules — an all-day event is bounded
    /// by midnights of the account's zone — and the evaluations' and slot windows' conflicts with classes and
    /// events are computed from what is there. Its notification settings and feeds are in memory too
    /// (`FakeSettingsServer`, `FakeFeedServer`), its notification history is `SampleNotifications`, and deleting the
    /// account starts it over. Its device registrations are kept per account with the server's checks.
    struct UITestTransport: ClientTransport {
        /// The session of a 42 login: what `-uiTestSignedIn` starts with and what a code exchange gives.
        static let sessionToken = "ui-test-session"
        /// The session of the reviewer login.
        static let demoSessionToken = "ui-test-demo-session"
        /// What stands in for the APNs token under `-uiTesting`: 32 bytes, as a real one.
        static let pushToken = Data((0..<32).map { UInt8(($0 * 37 + 11) % 256) })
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
        private let state: OSAllocatedUnfairLock<State>

        /// What changes while the app runs.
        private struct State: Sendable {
            /// The zone `updateMe` gave the student.
            var studentZoneIdentifier: String?
            /// The language `updateMe` gave the student.
            var studentLocale: Components.Schemas.Locale?
            var agendasServed = 0
            /// Each account's timetable sets.
            var demoTimetables: FakeTimetableServer
            var studentTimetables: FakeTimetableServer
            /// Each account's events.
            var demoEvents: FakeEventServer
            var studentEvents: FakeEventServer
            /// Each account's notification settings.
            var demoSettings = FakeSettingsServer()
            var studentSettings = FakeSettingsServer()
            /// Each account's feeds.
            var demoFeeds = FakeFeedServer()
            var studentFeeds = FakeFeedServer()
            /// Each account's device registrations, by install id.
            var demoDevices: [String: Components.Schemas.DeviceInput] = [:]
            var studentDevices: [String: Components.Schemas.DeviceInput] = [:]
        }

        /// The moment the server started: the notification history hangs on it so that its pages stay put.
        let startedAt: Date
        /// The evaluations the notifications point at: Monday's of this week, which the app has loaded, and
        /// Monday's three weeks on, which it has not.
        let notificationEvaluations: SampleNotifications.EvaluationIDs
        /// The exam the exam notifications point at: next week's Friday exam, always ahead and so in the range the
        /// Home tab loads (1.1).
        let notificationExam: Int64

        init(options: UITestOptions = UITestOptions(), now: Date = Date(), timeZone: TimeZone = .current) {
            self.options = options
            self.timeZone = timeZone
            startedAt = now
            originHour = SampleAgenda.originHour(now: now, timeZone: timeZone)
            let thisWeek = TimeRules.weekStart(containing: now, in: timeZone)
            notificationEvaluations = SampleNotifications.EvaluationIDs(
                cached: SampleAgenda.evaluationID(weekStart: thisWeek, ordinal: 1),
                fetched: SampleAgenda.evaluationID(
                    weekStart: TimeRules.weekStart(thisWeek, offsetBy: 3, in: timeZone), ordinal: 1))
            notificationExam = SampleExams.examID(weekStart: TimeRules.weekStart(thisWeek, offsetBy: 1, in: timeZone))
            studentZoneIdentifier =
                options.scenario == .timeZone ? Self.zone(awayFrom: timeZone, now: now) : timeZone.identifier
            let timetables = FakeTimetableServer(
                sets: SampleTimetables.sets(now: now, originHour: originHour, timeZone: timeZone))
            // The student's all-day events were stored in the zone the account has on the server at launch.
            let studentZone = TimeZone(identifier: studentZoneIdentifier) ?? timeZone
            state = OSAllocatedUnfairLock(
                initialState: State(
                    demoTimetables: timetables, studentTimetables: timetables,
                    demoEvents: FakeEventServer(originHour: originHour, timeZone: timeZone, allDayZone: timeZone),
                    studentEvents: FakeEventServer(originHour: originHour, timeZone: timeZone, allDayZone: studentZone)
                ))
        }

        /// The demo account of the reviewer login.
        var demoUser: Components.Schemas.User {
            SampleAgenda.user(timeZone: timeZone)
        }

        /// The account of a 42 login, in the zone and language the scenario or a later `updateMe` gave it.
        var student: Components.Schemas.User {
            let (zone, locale) = state.withLock { ($0.studentZoneIdentifier, $0.studentLocale) }
            var user = SampleAgenda.student(timeZoneIdentifier: zone ?? studentZoneIdentifier)
            if let locale {
                user.locale = locale
            }
            return user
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
                let agenda = agenda(from: from, to: to, isDemo: isDemo, synced: true)
                state.withLock { $0.agendasServed += 1 }
                return try Self.json(.ok, agenda)
            case (.get, "/me/logtime"):
                let month = SampleLogtime.month(
                    requested: components?.queryItems?.first { $0.name == "month" }?.value, now: Date(),
                    asOf: startedAt, timeZone: timeZone)
                return try Self.json(.ok, month)
            case (.get, "/me/exams"):
                guard
                    let from = Self.date("from", in: components), let to = Self.date("to", in: components), from < to
                else {
                    return try Self.json(.badRequest, Components.Schemas._Error(code: .validation, message: "range"))
                }
                let exams = SampleExams.list(
                    from: from, to: to, asOf: startedAt, originHour: originHour, timeZone: timeZone,
                    items: agenda(from: from, to: to, isDemo: isDemo, synced: false).items)
                return try Self.json(.ok, exams)
            case (.post, "/auth/logout"):
                return (HTTPResponse(status: .noContent), nil)
            case (.delete, "/me"):
                // The account and everything it owns: the next login of that account starts from the samples.
                state.withLock { state in
                    if isDemo {
                        state.demoSettings = FakeSettingsServer()
                        state.demoFeeds = FakeFeedServer()
                    } else {
                        state.studentSettings = FakeSettingsServer()
                        state.studentFeeds = FakeFeedServer()
                    }
                }
                return (HTTPResponse(status: .noContent), nil)
            case (.get, "/me/settings"):
                return try Self.json(.ok, withSettings(isDemo: isDemo) { $0.settings })
            case (.put, "/me/settings"):
                return try await replaceSettings(body, isDemo: isDemo)
            case (.get, "/me/notifications"):
                let page = SampleNotifications.page(
                    now: startedAt, limit: Self.integer("limit", in: components),
                    offset: Self.integer("offset", in: components), evaluationIDs: notificationEvaluations,
                    examID: notificationExam)
                return try Self.json(.ok, page)
            case (.get, "/me/evaluations"):
                guard
                    let from = Self.date("from", in: components), let to = Self.date("to", in: components), from < to
                else {
                    return try Self.json(.badRequest, Components.Schemas._Error(code: .validation, message: "range"))
                }
                let agenda = agenda(from: from, to: to, isDemo: isDemo, synced: false)
                let evaluations = agenda.items.compactMap { item -> Components.Schemas.Evaluation? in
                    if case .evaluation(let evaluation) = item { return evaluation }
                    return nil
                }
                return try Self.json(.ok, evaluations)
            default:
                if let route = DeviceRoute(method: request.method, path: components?.path ?? "") {
                    return try await devices(route, body: body, isDemo: isDemo)
                }
                if let route = FeedRoute(method: request.method, path: components?.path ?? "") {
                    return try await feeds(route, body: body, isDemo: isDemo)
                }
                if let route = TimetableRoute(method: request.method, path: components?.path ?? "") {
                    return try await timetables(route, body: body, isDemo: isDemo)
                }
                if let route = EventRoute(method: request.method, path: components?.path ?? "") {
                    return try await events(route, body: body, isDemo: isDemo)
                }
                return try Self.json(.notFound, Components.Schemas._Error(code: .not_found, message: "not found"))
            }
        }

        /// The account's agenda for `[from, to)` as of now: the sample pattern with the account's timetable sets
        /// and events. `synced` puts the student's last sync time on it, as `getAgenda` does.
        private func agenda(from: Date, to: Date, isDemo: Bool, synced: Bool) -> Components.Schemas.Agenda {
            let now = Date()
            return SampleAgenda.agenda(
                from: from, to: to, now: now, originHour: originHour, timeZone: timeZone,
                login: isDemo ? SampleAgenda.demoLogin : SampleAgenda.studentLogin,
                lastSyncAt: synced && !isDemo ? now.addingTimeInterval(-lastSyncAge) : nil,
                timetables: withTimetables(isDemo: isDemo) { $0.sets },
                events: withEvents(isDemo: isDemo) { $0.events(from: from, to: to) })
        }

        // MARK: - Devices

        /// The device operations of the spec, by method and path: `/me/devices/{installId}`.
        private enum DeviceRoute {
            case register(installID: String)
            case unregister(installID: String)

            init?(method: HTTPRequest.Method, path: String) {
                let parts = path.split(separator: "/").map(String.init)
                guard parts.count == 3, parts[0] == "me", parts[1] == "devices" else { return nil }
                switch method {
                case .put: self = .register(installID: parts[2])
                case .delete: self = .unregister(installID: parts[2])
                default: return nil
                }
            }
        }

        /// `registerDevice` keeps the install under the account with the server's checks (`notifications.go`: an
        /// iOS token comes with its gateway, a zone is an IANA name) and answers the device; `unregisterDevice`
        /// forgets it and is a 204 either way.
        private func devices(_ route: DeviceRoute, body: HTTPBody?, isDemo: Bool) async throws -> (
            HTTPResponse, HTTPBody?
        ) {
            switch route {
            case .register(let installID):
                var data = Data()
                if let body {
                    data = try await Data(collecting: body, upTo: 1 << 16)
                }
                let input: Components.Schemas.DeviceInput
                do {
                    input = try JSONDecoder().decode(Components.Schemas.DeviceInput.self, from: data)
                } catch {
                    return try Self.rejected(.validation(["body": "invalid JSON body"]))
                }
                if let fields = Self.deviceRejection(input) {
                    return try Self.rejected(.validation(fields))
                }
                let id = withDevices(isDemo: isDemo) { devices -> Int64 in
                    devices[installID] = input
                    return Int64(devices.keys.sorted().firstIndex(of: installID).map { $0 + 1 } ?? 1)
                }
                let device = Components.Schemas.Device(
                    value1: input,
                    value2: .init(id: id, install_id: installID, last_seen_at: Date(), invalidated_at: nil))
                return try Self.json(.ok, device)
            case .unregister(let installID):
                withDevices(isDemo: isDemo) { $0[installID] = nil }
                return (HTTPResponse(status: .noContent), nil)
            }
        }

        /// The server's checks on a registration, as its 400 `details`; nil when it passes.
        static func deviceRejection(_ input: Components.Schemas.DeviceInput) -> [String: String]? {
            var details: [String: String] = [:]
            switch input.platform {
            case .ios where input.push_token != nil && input.push_env == nil:
                details["push_env"] = "required"
            case .android where input.push_env != nil:
                details["push_env"] = "must be null for android"
            default:
                break
            }
            if let zone = input.timezone, TimeZone(identifier: zone) == nil || zone == "Local" {
                details["timezone"] = "must be an IANA zone name like Asia/Seoul"
            }
            return details.isEmpty ? nil : details
        }

        /// The account's registrations, by install id: what the tests look at.
        func registeredDevices(isDemo: Bool) -> [String: Components.Schemas.DeviceInput] {
            withDevices(isDemo: isDemo) { $0 }
        }

        private func withDevices<Value: Sendable>(
            isDemo: Bool, _ body: @Sendable (inout [String: Components.Schemas.DeviceInput]) throws -> Value
        ) rethrows -> Value {
            try state.withLock { state in
                if isDemo {
                    return try body(&state.demoDevices)
                }
                return try body(&state.studentDevices)
            }
        }

        // MARK: - Push

        /// `-uiTestOpenPush <kind>`: the payload a push of that kind carries, pointing at what this server has —
        /// this week's Monday evaluation for the evaluation kinds and the conflict (in the agenda the app loads),
        /// next week's Tuesday window for the slot reminder (always ahead, so something of it can be booked), next
        /// Monday for the digest, next week's Friday exam for the exam kinds (1.1). nil for a kind the server does not
        /// send.
        func pushNotice(kind: String) -> PushNotice? {
            guard let payload = Components.Schemas.Notification.kindPayload(rawValue: kind) else { return nil }
            let thisWeek = TimeRules.weekStart(containing: startedAt, in: timeZone)
            let nextWeek = TimeRules.weekStart(thisWeek, offsetBy: 1, in: timeZone)
            var userInfo: [AnyHashable: Any] = ["kind": kind, "notification_id": 9000]
            switch payload {
            case .eval_reminder, .eval_created, .eval_cancelled, .eval_rescheduled, .conflict:
                userInfo["evaluation_id"] = Int(notificationEvaluations.cached)
            case .slot_reminder:
                let window = SampleAgenda.tuesdayWindow(weekStart: nextWeek, originHour: originHour, timeZone: timeZone)
                userInfo["window_begin"] = window.begin.formatted(.iso8601)
                userInfo["window_end"] = window.end.formatted(.iso8601)
            case .daily_digest:
                userInfo["date"] = LocalDate(nextWeek, in: timeZone).apiString
            case .intra_token_invalid:
                userInfo["action"] = "login"
            case .exam_reminder, .exam_conflict:
                userInfo["exam_id"] = Int(notificationExam)
            case .exam_slot_open:
                userInfo["exam_id"] = Int(notificationExam)
                let window = SampleAgenda.fridaySlot(weekStart: nextWeek, originHour: originHour, timeZone: timeZone)
                userInfo["window_begin"] = window.begin.formatted(.iso8601)
                userInfo["window_end"] = window.end.formatted(.iso8601)
            }
            return PushNotice(userInfo: userInfo)
        }

        // MARK: - Settings

        /// `PUT /me/settings` on the account's settings: 400 with the fields when the rules refuse it.
        private func replaceSettings(_ body: HTTPBody?, isDemo: Bool) async throws -> (HTTPResponse, HTTPBody?) {
            let data: Data
            if let body {
                data = try await Data(collecting: body, upTo: 1 << 20)
            } else {
                data = Data()
            }
            do {
                let settings = try withSettings(isDemo: isDemo) { try $0.replace(data) }
                return try Self.json(.ok, settings)
            } catch let rejection as FakeSettingsServer.Rejection {
                return try Self.rejected(.validation(rejection.details))
            }
        }

        private func withSettings<Value: Sendable>(
            isDemo: Bool, _ body: @Sendable (inout FakeSettingsServer) throws -> Value
        ) rethrows -> Value {
            try state.withLock { state in
                if isDemo {
                    return try body(&state.demoSettings)
                }
                return try body(&state.studentSettings)
            }
        }

        // MARK: - Feeds

        /// The feed operations of the spec, by method and path.
        private enum FeedRoute {
            case list
            case create
            case revoke(Int64)

            /// `/me/feeds`, `/me/feeds/{id}`.
            init?(method: HTTPRequest.Method, path: String) {
                let parts = path.split(separator: "/").map(String.init)
                guard parts.count >= 2, parts.count <= 3, parts[0] == "me", parts[1] == "feeds" else { return nil }
                let feed = parts.count > 2 ? Int64(parts[2]) : nil
                switch (method, parts.count, feed) {
                case (.get, 2, _): self = .list
                case (.post, 2, _): self = .create
                case (.delete, 3, let feed?): self = .revoke(feed)
                default: return nil
                }
            }
        }

        /// One feed operation on the account's feeds: the URL goes out with the 201 and nowhere else.
        private func feeds(_ route: FeedRoute, body: HTTPBody?, isDemo: Bool) async throws -> (HTTPResponse, HTTPBody?)
        {
            do {
                switch route {
                case .list:
                    return try Self.json(.ok, withFeeds(isDemo: isDemo) { $0.feeds })
                case .create:
                    let input: Components.Schemas.FeedInput?
                    if let body {
                        let data = try await Data(collecting: body, upTo: 1 << 16)
                        input = try? JSONDecoder().decode(Components.Schemas.FeedInput.self, from: data)
                    } else {
                        input = nil
                    }
                    let now = Date()
                    let created = try withFeeds(isDemo: isDemo) { try $0.create(input, now: now) }
                    return try Self.json(.created, Components.Schemas.FeedCreated(feed: created.feed, url: created.url))
                case .revoke(let id):
                    try withFeeds(isDemo: isDemo) { try $0.revoke(id: id) }
                    return (HTTPResponse(status: .noContent), nil)
                }
            } catch let rejection as FakeFeedServer.Rejection {
                switch rejection {
                case .notFound:
                    return try Self.rejected(.notFound)
                case .validation(let fields):
                    return try Self.rejected(.validation(fields))
                }
            }
        }

        private func withFeeds<Value: Sendable>(
            isDemo: Bool, _ body: @Sendable (inout FakeFeedServer) throws -> Value
        ) rethrows -> Value {
            try state.withLock { state in
                if isDemo {
                    return try body(&state.demoFeeds)
                }
                return try body(&state.studentFeeds)
            }
        }

        // MARK: - Events

        /// The event operations of the spec that write, by method and path.
        private enum EventRoute {
            case create
            case update(Int64)
            case delete(Int64)

            /// `/me/events`, `/me/events/{id}`.
            init?(method: HTTPRequest.Method, path: String) {
                let parts = path.split(separator: "/").map(String.init)
                guard parts.count >= 2, parts.count <= 3, parts[0] == "me", parts[1] == "events" else { return nil }
                let event = parts.count > 2 ? Int64(parts[2]) : nil
                switch (method, parts.count, event) {
                case (.post, 2, _): self = .create
                case (.patch, 3, let event?): self = .update(event)
                case (.delete, 3, let event?): self = .delete(event)
                default: return nil
                }
            }
        }

        /// One event operation on the account's events; what the rules refuse is answered as the server answers
        /// it — 404, or 400 with the fields. An all-day event is checked against the account's zone as it is now.
        private func events(_ route: EventRoute, body: HTTPBody?, isDemo: Bool) async throws -> (
            HTTPResponse, HTTPBody?
        ) {
            var data = Data()
            if let body {
                data = try await Data(collecting: body, upTo: 1 << 20)
            }
            let zone = TimeZone(identifier: isDemo ? demoUser.timezone : student.timezone) ?? timeZone
            do {
                switch route {
                case .create:
                    let input = try Self.decodedEvent(data)
                    let event = try withEvents(isDemo: isDemo) { try $0.create(input, zone: zone) }
                    return try Self.json(.created, event)
                case .update(let id):
                    let input = try Self.decodedEvent(data)
                    let event = try withEvents(isDemo: isDemo) { try $0.update(id: id, input, zone: zone) }
                    return try Self.json(.ok, event)
                case .delete(let id):
                    try withEvents(isDemo: isDemo) { try $0.delete(id: id) }
                    return (HTTPResponse(status: .noContent), nil)
                }
            } catch let rejection as FakeEventServer.Rejection {
                switch rejection {
                case .notFound:
                    return try Self.rejected(.notFound)
                case .validation(let fields):
                    return try Self.rejected(.validation(fields))
                }
            }
        }

        /// The body as the app's client encodes it: dates in RFC 3339.
        private static func decodedEvent(_ data: Data) throws -> Components.Schemas.PersonalEventInput {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .custom { decoder in
                let text = try decoder.singleValueContainer().decode(String.self)
                return try LenientISO8601DateTranscoder().decode(text)
            }
            do {
                return try decoder.decode(Components.Schemas.PersonalEventInput.self, from: data)
            } catch {
                throw FakeEventServer.Rejection.validation(["body": "invalid JSON body"])
            }
        }

        private func withEvents<Value: Sendable>(
            isDemo: Bool, _ body: @Sendable (inout FakeEventServer) throws -> Value
        ) rethrows -> Value {
            try state.withLock { state in
                if isDemo {
                    return try body(&state.demoEvents)
                }
                return try body(&state.studentEvents)
            }
        }

        // MARK: - Timetables

        /// The timetable operations of the spec, by method and path.
        private enum TimetableRoute {
            case list
            case create
            case update(Int64)
            case delete(Int64)
            case createItem(timetable: Int64)
            case replaceItem(timetable: Int64, item: Int64)
            case deleteItem(timetable: Int64, item: Int64)

            /// `/me/timetables`, `/me/timetables/{id}`, `/me/timetables/{id}/items`, `…/items/{itemId}`.
            init?(method: HTTPRequest.Method, path: String) {
                let parts = path.split(separator: "/").map(String.init)
                guard parts.count >= 2, parts.count <= 5, parts[0] == "me", parts[1] == "timetables" else {
                    return nil
                }
                let timetable = parts.count > 2 ? Int64(parts[2]) : nil
                let isItems = parts.count > 3 && parts[3] == "items"
                let item = parts.count > 4 ? Int64(parts[4]) : nil
                switch (method, parts.count, timetable, item) {
                case (.get, 2, _, _): self = .list
                case (.post, 2, _, _): self = .create
                case (.patch, 3, let timetable?, _): self = .update(timetable)
                case (.delete, 3, let timetable?, _): self = .delete(timetable)
                case (.post, 4, let timetable?, _) where isItems: self = .createItem(timetable: timetable)
                case (.put, 5, let timetable?, let item?) where isItems:
                    self = .replaceItem(timetable: timetable, item: item)
                case (.delete, 5, let timetable?, let item?) where isItems:
                    self = .deleteItem(timetable: timetable, item: item)
                default: return nil
                }
            }
        }

        /// One timetable operation on the account's sets; what the rules refuse is answered as the server answers
        /// it — 404, 400 with the fields, 409 with the cell.
        private func timetables(
            _ route: TimetableRoute, body: HTTPBody?, isDemo: Bool
        ) async throws -> (HTTPResponse, HTTPBody?) {
            var data = Data()
            if let body {
                data = try await Data(collecting: body, upTo: 1 << 20)
            }
            func decoded<Input: Decodable>(_ type: Input.Type) throws -> Input {
                do {
                    return try JSONDecoder().decode(type, from: data)
                } catch {
                    throw FakeTimetableServer.Rejection.validation(["body": "invalid JSON body"])
                }
            }
            do {
                switch route {
                case .list:
                    return try Self.json(.ok, withTimetables(isDemo: isDemo) { $0.sets })
                case .create:
                    let input = try decoded(Components.Schemas.TimetableInput.self)
                    let set = try withTimetables(isDemo: isDemo) { try $0.create(input, now: Date()) }
                    return try Self.json(.created, set)
                case .update(let id):
                    let input = try decoded(Components.Schemas.TimetableInput.self)
                    let set = try withTimetables(isDemo: isDemo) { try $0.update(id: id, input, now: Date()) }
                    return try Self.json(.ok, set)
                case .delete(let id):
                    try withTimetables(isDemo: isDemo) { try $0.delete(id: id) }
                    return (HTTPResponse(status: .noContent), nil)
                case .createItem(let timetable):
                    let input = try decoded(Components.Schemas.TimetableItemInput.self)
                    let item = try withTimetables(isDemo: isDemo) { try $0.createItem(in: timetable, input) }
                    return try Self.json(.created, item)
                case .replaceItem(let timetable, let id):
                    let input = try decoded(Components.Schemas.TimetableItemInput.self)
                    let item = try withTimetables(isDemo: isDemo) {
                        try $0.replaceItem(id: id, in: timetable, input)
                    }
                    return try Self.json(.ok, item)
                case .deleteItem(let timetable, let id):
                    try withTimetables(isDemo: isDemo) { try $0.deleteItem(id: id, in: timetable) }
                    return (HTTPResponse(status: .noContent), nil)
                }
            } catch let rejection as FakeTimetableServer.Rejection {
                return try Self.rejected(rejection)
            }
        }

        private func withTimetables<Value: Sendable>(
            isDemo: Bool, _ body: @Sendable (inout FakeTimetableServer) throws -> Value
        ) rethrows -> Value {
            try state.withLock { state in
                if isDemo {
                    return try body(&state.demoTimetables)
                }
                return try body(&state.studentTimetables)
            }
        }

        private static func rejected(_ rejection: FakeTimetableServer.Rejection) throws -> (HTTPResponse, HTTPBody?) {
            typealias Details = Components.Schemas._Error.detailsPayload
            switch rejection {
            case .notFound:
                return try json(.notFound, Components.Schemas._Error(code: .not_found, message: "not found"))
            case .validation(let fields):
                let details = Details(
                    additionalProperties: try .init(unvalidatedValue: fields.mapValues { $0 as (any Sendable)? }))
                return try json(
                    .badRequest, Components.Schemas._Error(code: .validation, message: "invalid", details: details))
            case .overlap(let weekday, let startMinute, let endMinute):
                let details = Details(
                    additionalProperties: try .init(unvalidatedValue: [
                        "weekday": weekday, "start_minute": startMinute, "end_minute": endMinute,
                    ]))
                return try json(
                    .conflict,
                    Components.Schemas._Error(
                        code: .overlap, message: "a cell overlaps another cell of this timetable", details: details))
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

        /// `updateMe`: a zone this system knows becomes the student's, as does a language of the spec's enum (the
        /// decoder refuses any other); anything else is a 400, as on the server.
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
            if let locale = payload?.locale {
                state.withLock { $0.studentLocale = locale }
            }
            return try Self.json(.ok, student)
        }

        /// A whole number among the query parameters.
        private static func integer(_ name: String, in components: URLComponents?) -> Int? {
            components?.queryItems?.first { $0.name == name }?.value.flatMap(Int.init)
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
