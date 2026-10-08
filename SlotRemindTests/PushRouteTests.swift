import Foundation
import Testing

@testable import SlotRemind

/// Where a push payload leads (docs/app-ios.md §5.3): the eight kinds the server sends, numbers however the
/// payload typed them, dates that do not parse, and payloads with nothing in them.
@Suite("PushRoute")
struct PushRouteTests {
    static let begin = Date(timeIntervalSince1970: 1_791_342_000)
    static let end = Date(timeIntervalSince1970: 1_791_345_600)

    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        let userInfo: [String: any Sendable]
        let kind: NotificationItem.Kind?
        let route: PushRoute

        var testDescription: String { name }
    }

    static let cases: [Case] = [
        Case(
            name: "eval_reminder", userInfo: ["kind": "eval_reminder", "evaluation_id": 7201, "notification_id": 9000],
            kind: .evaluationReminder, route: .evaluation(id: 7201)),
        Case(
            name: "eval_created", userInfo: ["kind": "eval_created", "evaluation_id": 7202],
            kind: .evaluationCreated, route: .evaluation(id: 7202)),
        Case(
            name: "eval_cancelled", userInfo: ["kind": "eval_cancelled", "evaluation_id": 7199],
            kind: .evaluationCancelled, route: .evaluation(id: 7199)),
        Case(
            name: "eval_rescheduled", userInfo: ["kind": "eval_rescheduled", "evaluation_id": 7202],
            kind: .evaluationRescheduled, route: .evaluation(id: 7202)),
        Case(
            name: "slot_reminder",
            userInfo: [
                "kind": "slot_reminder", "window_begin": "2026-10-07T03:00:00Z", "window_end": "2026-10-07T04:00:00Z",
            ],
            kind: .slotReminder, route: .slotWindow(begin: begin, end: end)),
        Case(
            name: "slot_reminder without an end",
            userInfo: ["kind": "slot_reminder", "window_begin": "2026-10-07T03:00:00Z"],
            kind: .slotReminder, route: .slotWindow(begin: begin, end: nil)),
        Case(
            name: "conflict about an evaluation", userInfo: ["kind": "conflict", "evaluation_id": 7201],
            kind: .conflict, route: .evaluation(id: 7201)),
        Case(
            name: "conflict about a window",
            userInfo: [
                "kind": "conflict", "window_begin": "2026-10-07T03:00:00Z", "window_end": "2026-10-07T04:00:00Z",
            ],
            kind: .conflict, route: .slotWindow(begin: begin, end: end)),
        Case(
            name: "daily_digest", userInfo: ["kind": "daily_digest", "date": "2026-10-13"],
            kind: .dailyDigest, route: .day(LocalDate(year: 2026, month: 10, day: 13))),
        Case(
            name: "intra_token_invalid", userInfo: ["kind": "intra_token_invalid", "action": "login"],
            kind: .intraTokenInvalid, route: .login),
        Case(
            name: "an id as a Double", userInfo: ["kind": "eval_reminder", "evaluation_id": 7201.0],
            kind: .evaluationReminder, route: .evaluation(id: 7201)),
        Case(
            name: "an id as an Int64", userInfo: ["kind": "eval_reminder", "evaluation_id": Int64(7201)],
            kind: .evaluationReminder, route: .evaluation(id: 7201)),
        Case(
            name: "an id as an NSNumber", userInfo: ["kind": "eval_reminder", "evaluation_id": NSNumber(value: 7201)],
            kind: .evaluationReminder, route: .evaluation(id: 7201)),
        Case(
            name: "an id with a fraction", userInfo: ["kind": "eval_reminder", "evaluation_id": 7201.5],
            kind: .evaluationReminder, route: .week),
        Case(
            name: "an id as text", userInfo: ["kind": "eval_reminder", "evaluation_id": "7201"],
            kind: .evaluationReminder, route: .week),
        Case(
            name: "a window that does not parse", userInfo: ["kind": "slot_reminder", "window_begin": "tomorrow"],
            kind: .slotReminder, route: .week),
        Case(
            name: "a window whose end does not parse",
            userInfo: ["kind": "slot_reminder", "window_begin": "2026-10-07T03:00:00Z", "window_end": "later"],
            kind: .slotReminder, route: .slotWindow(begin: begin, end: nil)),
        Case(
            name: "a digest date that does not parse", userInfo: ["kind": "daily_digest", "date": "2026-10-7"],
            kind: .dailyDigest, route: .week),
        Case(name: "a conflict with nothing", userInfo: ["kind": "conflict"], kind: .conflict, route: .week),
        Case(
            name: "a kind this app does not know", userInfo: ["kind": "weekly_report", "evaluation_id": 7201],
            kind: nil, route: .week),
        Case(name: "no kind", userInfo: ["evaluation_id": 7201], kind: nil, route: .week),
        Case(name: "nothing", userInfo: [:], kind: nil, route: .week),
    ]

    @Test("a payload is read into its kind and route", arguments: cases)
    func parse(_ testCase: Case) {
        var userInfo: [AnyHashable: Any] = [:]
        for (key, value) in testCase.userInfo {
            userInfo[key] = value
        }
        let notice = PushNotice(userInfo: userInfo)
        #expect(notice.kind == testCase.kind)
        #expect(notice.route == testCase.route)
    }

    @Test("the notification's id is read when it is there, and the agenda kinds are told from the rest")
    func noticeDetails() {
        let reminder = PushNotice(userInfo: ["kind": "eval_reminder", "evaluation_id": 1, "notification_id": 9000])
        #expect(reminder.notificationID == 9000 && reminder.concernsAgenda)
        #expect(PushNotice(userInfo: ["kind": "slot_reminder"]).concernsAgenda)
        #expect(PushNotice(userInfo: ["kind": "conflict"]).concernsAgenda)
        #expect(!PushNotice(userInfo: ["kind": "daily_digest"]).concernsAgenda)
        #expect(!PushNotice(userInfo: ["kind": "intra_token_invalid"]).concernsAgenda)
        #expect(!PushNotice(userInfo: [:]).concernsAgenda)
        #expect(PushNotice(userInfo: [:]).notificationID == nil)
    }

    @Test("a history row has the route its push would have carried; a digest or an expired login has none")
    func rowRoutes() {
        func item(kind: NotificationItem.Kind, evaluationID: Int64? = nil, begin: Date? = nil, end: Date? = nil)
            -> NotificationItem
        {
            NotificationItem(
                id: 1, kind: kind, title: "", body: "", status: .sent, scheduledFor: Self.begin, sentAt: nil,
                createdAt: Self.begin, evaluationID: evaluationID, slotWindowBegin: begin, slotWindowEnd: end)
        }
        #expect(PushRoute(item(kind: .evaluationReminder, evaluationID: 7)) == .evaluation(id: 7))
        #expect(
            PushRoute(item(kind: .slotReminder, begin: Self.begin, end: Self.end))
                == .slotWindow(begin: Self.begin, end: Self.end))
        #expect(PushRoute(item(kind: .conflict, evaluationID: 7, begin: Self.begin)) == .evaluation(id: 7))
        #expect(PushRoute(item(kind: .dailyDigest)) == nil)
        #expect(PushRoute(item(kind: .intraTokenInvalid)) == nil)
    }
}
