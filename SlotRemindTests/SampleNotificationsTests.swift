import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The step 5 parts of the `-uiTesting` server (docs/app-ios.md §9): the notification history it pages out, the
/// settings and feeds it keeps under the server's rules, and the HTTP round trips through the generated client.
@MainActor
@Suite("Sample notifications, settings and feeds")
struct SampleNotificationsTests {
    nonisolated static let seoul = SampleAgendaTests.seoul
    /// Wednesday 2026-10-07 12:00 KST.
    nonisolated static let now = SampleAgendaTests.at(7, 12)
    nonisolated static let ids = SampleNotifications.EvaluationIDs(cached: 101, fetched: 202)
    nonisolated static let examID: Int64 = 303

    // MARK: - Notifications

    @Test("forty-five notifications, newest first, every kind and status, ids counting down")
    func notifications() {
        let all = SampleNotifications.notifications(now: Self.now, evaluationIDs: Self.ids, examID: Self.examID)
        #expect(all.count == SampleNotifications.count)
        #expect(all.map(\.id) == (0..<45).map { 9000 - Int64($0) })
        #expect(zip(all, all.dropFirst()).allSatisfy { $0.scheduled_for > $1.scheduled_for })
        #expect(Set(all.map(\.kind)) == Set(Components.Schemas.Notification.kindPayload.allCases))
        #expect(Set(all.map(\.status)) == Set(Components.Schemas.Notification.statusPayload.allCases))
        #expect(all[0].status == .pending && all[0].scheduled_for > Self.now, "the newest is still ahead")
        #expect(all.dropFirst().allSatisfy { $0.scheduled_for < Self.now })
        #expect(all.filter { $0.status == .sent }.allSatisfy { $0.sent_at != nil })
        #expect(all.filter { $0.status != .sent }.allSatisfy { $0.sent_at == nil })
        #expect(all.allSatisfy { !$0.title.isEmpty && !$0.body.isEmpty })
    }

    @Test(
        "the evaluation ids alternate between one in the loaded agenda and one to fetch; other kinds carry their own data"
    )
    func data() throws {
        let items = SampleNotifications.notifications(now: Self.now, evaluationIDs: Self.ids, examID: Self.examID)
            .map(NotificationItem.init)
        let evaluationKinds: Set<NotificationItem.Kind> = [
            .evaluationReminder, .evaluationCreated, .conflict, .evaluationRescheduled, .evaluationCancelled,
        ]
        let examKinds: Set<NotificationItem.Kind> = [.examReminder, .examConflict, .examSlotOpen]
        let cycle = SampleNotifications.kinds.count
        for (index, item) in items.enumerated() {
            let kind = try #require(item.kind)
            if evaluationKinds.contains(kind) {
                let expected = (index / cycle).isMultiple(of: 2) ? Self.ids.cached : Self.ids.fetched
                #expect(item.evaluationID == expected, "item \(index)")
            } else {
                #expect(item.evaluationID == nil, "item \(index)")
            }
            #expect((item.examID == Self.examID) == examKinds.contains(kind), "item \(index)")
            let hasWindow = kind == .slotReminder || kind == .examSlotOpen
            #expect((item.slotWindowBegin != nil) == hasWindow, "item \(index)")
            #expect((item.slotWindowEnd != nil) == hasWindow, "item \(index)")
        }
        #expect(items[0].evaluationID == Self.ids.cached && items[cycle].evaluationID == Self.ids.fetched)
        #expect(PushRoute(items[10]) == .exam(id: Self.examID), "an exam_slot_open row opens its exam")
    }

    @Test("pages: the default 30 then 15, next_offset until the end, the limit clamped to the server's bounds")
    func pages() {
        let first = SampleNotifications.page(
            now: Self.now, limit: nil, offset: nil, evaluationIDs: Self.ids, examID: Self.examID)
        #expect(first.items.count == 30 && first.next_offset == 30)
        let second = SampleNotifications.page(
            now: Self.now, limit: 30, offset: 30, evaluationIDs: Self.ids, examID: Self.examID)
        #expect(second.items.count == 15 && second.next_offset == nil)
        #expect(first.items.last?.id == 8971 && second.items.first?.id == 8970, "no gap, no overlap")
        let small = SampleNotifications.page(
            now: Self.now, limit: 10, offset: 40, evaluationIDs: Self.ids, examID: Self.examID)
        #expect(small.items.count == 5 && small.next_offset == nil)
        #expect(
            SampleNotifications.page(now: Self.now, limit: 500, offset: 0, evaluationIDs: Self.ids, examID: Self.examID)
                .items.count == 45)
        #expect(
            SampleNotifications.page(now: Self.now, limit: 0, offset: 0, evaluationIDs: Self.ids, examID: Self.examID)
                .items.count == 1)
        #expect(
            SampleNotifications.page(
                now: Self.now, limit: 30, offset: 100, evaluationIDs: Self.ids, examID: Self.examID
            ).items.isEmpty)
    }

    // MARK: - Settings

    static func body(_ json: String) -> Data { Data(json.utf8) }

    @Test("a PUT replaces the row: leads sorted and deduplicated, a missing boolean false")
    func settingsReplace() throws {
        var server = FakeSettingsServer()
        #expect(server.settings == NotificationSettings.defaults.schema)
        let stored = try server.replace(
            Self.body(
                #"{"eval_reminder_leads":[15,60,15,1440],"slot_reminder_leads":[],"notify_eval_created":true,"daily_digest_minute":540,"quiet_hours":{"start_minute":1380,"end_minute":480}}"#
            ))
        #expect(stored.eval_reminder_leads == [1440, 60, 15] && stored.slot_reminder_leads == [])
        #expect(stored.notify_eval_created && !stored.notify_eval_cancelled && !stored.notify_conflict)
        #expect(stored.daily_digest_minute == 540)
        #expect(stored.quiet_hours?.value1.start_minute == 1380 && stored.quiet_hours?.value1.end_minute == 480)
        #expect(server.settings == stored)
    }

    nonisolated static let settingsRejections: [(body: String, key: String)] = [
        (#"{"eval_reminder_leads":[1,2,3,4,5,6,7,8,9,10,11]}"#, "eval_reminder_leads"),
        (#"{"eval_reminder_leads":[1,1,1,1,1,1,1,1,1,1,1]}"#, "eval_reminder_leads"),
        (#"{"slot_reminder_leads":[0]}"#, "slot_reminder_leads"),
        (#"{"slot_reminder_leads":[10081]}"#, "slot_reminder_leads"),
        (#"{"daily_digest_minute":1440}"#, "daily_digest_minute"),
        (#"{"quiet_hours":{"start_minute":600,"end_minute":600}}"#, "quiet_hours"),
        (#"{"quiet_hours":{"start_minute":-1,"end_minute":600}}"#, "quiet_hours"),
        ("not json", "body"),
    ]

    @Test("what the server refuses, with its key", arguments: settingsRejections)
    func settingsRejected(body: String, key: String) {
        var server = FakeSettingsServer()
        #expect(throws: FakeSettingsServer.Rejection.self) {
            try server.replace(Self.body(body))
        }
        do {
            _ = try server.replace(Self.body(body))
        } catch let rejection as FakeSettingsServer.Rejection {
            #expect(Set(rejection.details.keys) == [key])
        } catch {
            Issue.record("not a rejection: \(error)")
        }
        #expect(server.settings == NotificationSettings.defaults.schema, "nothing stored")
    }

    // MARK: - Feeds

    @Test(
        "a feed is made with the spec's defaults for a missing flag, its URL answered once, revoked by id, twenty at most"
    )
    func feeds() throws {
        var server = FakeFeedServer()
        let now = Self.now
        let first = try server.create(nil, now: now)
        #expect(
            first.feed.value2.id == 1 && first.feed.value2.created_at == now && first.feed.value2.last_fetched_at == nil
        )
        #expect(first.feed.value1.include_evaluations == true && first.feed.value1.include_slots == true)
        #expect(first.feed.value1.include_timetable == false && first.feed.value1.include_personal == false)
        #expect(first.url.hasPrefix(FakeFeedServer.baseURL) && first.url.hasSuffix(".ics"))
        let token = first.url.dropFirst(FakeFeedServer.baseURL.count).dropLast(4)
        #expect(
            token.count == 43 && token.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" },
            "32 random bytes as base64url")
        let second = try server.create(.init(include_evaluations: false, include_personal: true), now: now)
        #expect(
            second.feed.value2.id == 2 && second.feed.value1.include_evaluations == false
                && second.feed.value1.include_personal == true)
        #expect(second.url != first.url)
        #expect(server.feeds.map(\.value2.id) == [1, 2])

        try server.revoke(id: 1)
        #expect(server.feeds.map(\.value2.id) == [2])
        #expect(throws: FakeFeedServer.Rejection.notFound) { try server.revoke(id: 1) }

        for _ in server.feeds.count..<FakeFeedServer.maxActive {
            _ = try server.create(nil, now: now)
        }
        #expect(throws: FakeFeedServer.Rejection.validation(["feeds": "at most 20 active feeds; revoke one first"])) {
            try server.create(nil, now: now)
        }
    }

    // MARK: - Over HTTP

    @Test("the settings round-trip through the client: GET the defaults, PUT a change, GET it back; a bad PUT is a 400")
    func settingsTransport() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let client = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        let loaded = NotificationSettings(try await client.getNotificationSettings(.init()).ok.body.json)
        #expect(loaded == .defaults)
        var changed = loaded
        changed.evaluationLeads = [15, 90, 1440]
        changed.notifyConflict = false
        changed.quietHours = .standard
        let saved = NotificationSettings(
            try await client.updateNotificationSettings(.init(body: .json(changed.schema))).ok.body.json)
        #expect(saved == changed.normalized)
        #expect(NotificationSettings(try await client.getNotificationSettings(.init()).ok.body.json) == saved)
        var bad = saved
        bad.quietHours = QuietHours(startMinute: 10, endMinute: 10)
        let refused = try await client.updateNotificationSettings(.init(body: .json(bad.schema)))
        guard case .badRequest(let response) = refused else {
            Issue.record("expected a 400: \(refused)")
            return
        }
        #expect(
            APIFailure(try response.body.json)
                == .validation(["quiet_hours": "start and end must differ (omit quiet_hours to turn it off)"]))
        // The other account has its own row.
        let demo = try SampleAgendaTests.client(transport, token: UITestTransport.demoSessionToken)
        #expect(NotificationSettings(try await demo.getNotificationSettings(.init()).ok.body.json) == .defaults)
    }

    @Test("the history is paged through the client, and its first evaluation is one of the sample agenda's")
    func notificationsTransport() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let client = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        let first = NotificationPage(try await client.listNotifications(.init(query: .init())).ok.body.json)
        #expect(first.items.count == 30 && first.nextOffset == 30)
        let second = NotificationPage(
            try await client.listNotifications(.init(query: .init(limit: 30, offset: 30))).ok.body.json)
        #expect(second.items.count == 15 && second.nextOffset == nil)
        #expect(first.items.first?.evaluationID == transport.notificationEvaluations.cached)
        // That evaluation is Monday's of this week in the agenda…
        let weekStart = SampleAgendaTests.weekStart
        let agenda = try await client.getAgenda(
            .init(query: .init(from: weekStart, to: TimeRules.weekStart(weekStart, offsetBy: 1, in: Self.seoul)))
        ).ok.body.json.items.map(AgendaItem.init)
        #expect(Router.evaluation(id: transport.notificationEvaluations.cached, in: agenda) != nil)
        // …and the one to fetch is three weeks on, which `listEvaluations` answers.
        let fetched = try await client.listEvaluations(
            .init(query: .init(from: Self.now, to: Self.now.addingTimeInterval(30 * 86_400), include_cancelled: true))
        ).ok.body.json.map(Evaluation.init)
        #expect(fetched.contains { $0.id == transport.notificationEvaluations.fetched })
        #expect(Router.evaluation(id: transport.notificationEvaluations.fetched, in: agenda) == nil)
    }

    @Test(
        "feeds through the client: empty, made with the URL once, listed without it, revoked; the other account sees none"
    )
    func feedsTransport() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let client = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        #expect(try await client.listFeeds(.init()).ok.body.json.isEmpty)
        let created = try #require(
            FeedCreated(try await client.createFeed(.init(body: .json(.init(FeedInput())))).created.body.json))
        #expect(created.url.scheme == "https" && FeedLinks.webcal(from: created.url) != nil)
        let listed = try await client.listFeeds(.init()).ok.body.json.map(Feed.init)
        #expect(listed == [created.feed])
        let demo = try SampleAgendaTests.client(transport, token: UITestTransport.demoSessionToken)
        #expect(try await demo.listFeeds(.init()).ok.body.json.isEmpty)
        _ = try await client.revokeFeed(.init(path: .init(feedId: created.feed.id))).noContent
        #expect(try await client.listFeeds(.init()).ok.body.json.isEmpty)
        let gone = try await client.revokeFeed(.init(path: .init(feedId: created.feed.id)))
        guard case .notFound = gone else {
            Issue.record("expected a 404: \(gone)")
            return
        }
    }

    @Test("deleting the account answers 204 and starts its settings and feeds over; updateMe takes a language")
    func accountTransport() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let client = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        var changed = NotificationSettings.defaults
        changed.notifyConflict = false
        _ = try await client.updateNotificationSettings(.init(body: .json(changed.schema))).ok
        _ = try await client.createFeed(.init(body: .json(.init(FeedInput())))).created
        _ = try await client.deleteMe(.init()).noContent
        #expect(NotificationSettings(try await client.getNotificationSettings(.init()).ok.body.json) == .defaults)
        #expect(try await client.listFeeds(.init()).ok.body.json.isEmpty)

        let user = User(try await client.updateMe(.init(body: .json(.init(locale: .fr)))).ok.body.json)
        #expect(user.locale == .fr && user.timeZoneIdentifier == Self.seoul.identifier)
        #expect(User(try await client.getMe(.init()).ok.body.json).locale == .fr)
    }
}
