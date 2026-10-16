import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The notification history's model and words (docs/app-ios.md §4, design.md §4.4): the conversion, the symbol and
/// status of each kind, the day sections, and the 503 the feeds can meet.
@Suite("Notification model")
struct NotificationModelTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt

    static func page(_ fixture: String) throws -> NotificationPage {
        NotificationPage(
            try Fixtures.decode(Components.Schemas.NotificationPage.self, from: fixture))
    }

    @Test("a page converts: kinds, statuses, the evaluation id out of data, and the next offset")
    func conversion() throws {
        let page = try Self.page("notifications-page1")
        #expect(page.nextOffset == 3)
        #expect(page.items.map(\.id) == [903, 902, 901])
        #expect(page.items.map(\.kind) == [.evaluationReminder, .slotReminder, .evaluationCancelled])
        #expect(page.items.map(\.status) == [.pending, .sent, .failed])
        #expect(page.items.map(\.evaluationID) == [7201, nil, 7199])
        #expect(page.items.map(\.slotWindowBegin) == [nil, Date(timeIntervalSince1970: 1_791_336_600), nil])
        #expect(page.items.map(\.slotWindowEnd) == [nil, Date(timeIntervalSince1970: 1_791_340_200), nil])
        #expect(page.items[1].sentAt != nil && page.items[0].sentAt == nil)
        #expect(try Self.page("notifications-page2").nextOffset == nil)
        #expect(try Self.page("notifications-empty").items.isEmpty)
    }

    @Test("the evaluation id is read whatever number the decoder made of it; other data is ignored")
    func evaluationID() throws {
        func item(_ data: [String: (any Sendable)?]?) throws -> NotificationItem {
            let payload = try data.map {
                Components.Schemas.Notification.dataPayload(
                    additionalProperties: try OpenAPIObjectContainer(unvalidatedValue: $0))
            }
            return NotificationItem(
                Components.Schemas.Notification(
                    id: 1, kind: .conflict, title: "t", body: "b", data: payload, status: .sent,
                    scheduled_for: Date(timeIntervalSince1970: 0), created_at: Date(timeIntervalSince1970: 0)))
        }
        #expect(try item(["evaluation_id": 42]).evaluationID == 42)
        #expect(try item(["evaluation_id": 42.0]).evaluationID == 42)
        #expect(try item(["evaluation_id": "42"]).evaluationID == nil)
        #expect(try item(["action": "login"]).evaluationID == nil)
        #expect(try item(nil).evaluationID == nil)
        #expect(
            try item(["window_begin": "2026-10-07T01:30:00Z"]).slotWindowBegin
                == Date(timeIntervalSince1970: 1_791_336_600))
        #expect(try item(["window_begin": "2026-10-07T01:30:00.5Z"]).slotWindowBegin != nil, "fractional seconds too")
        #expect(
            try item(["window_begin": 1_791_336_600]).slotWindowBegin == nil, "a number is not how the server writes it"
        )
        #expect(try item(["window_begin": "yesterday"]).slotWindowBegin == nil)
        let both = try item(["window_begin": "2026-10-07T01:30:00Z", "window_end": "2026-10-07T02:30:00Z"])
        #expect(both.slotWindowEnd == Date(timeIntervalSince1970: 1_791_340_200))
        #expect(try item(["window_begin": "2026-10-07T01:30:00Z"]).slotWindowEnd == nil, "an older payload")
    }

    static let symbolCases: [(kind: NotificationItem.Kind?, symbol: String)] = [
        (.evaluationCreated, "calendar.badge.plus"),
        (.evaluationCancelled, "calendar.badge.minus"),
        (.evaluationRescheduled, "clock.arrow.2.circlepath"),
        (.evaluationReminder, "person.2"),
        (.slotReminder, "clock"),
        (.conflict, "exclamationmark.triangle"),
        (.dailyDigest, "sun.horizon"),
        (.intraTokenInvalid, "pause.circle"),
        (.examReminder, "pencil.and.list.clipboard"),
        (.examConflict, "exclamationmark.triangle"),
        (.examSlotOpen, "clock.badge.exclamationmark"),
        (nil, "bell"),
    ]

    @Test("each kind has its symbol (design.md §4.4), and a kind this app does not know a bell", arguments: symbolCases)
    func symbols(kind: NotificationItem.Kind?, symbol: String) {
        #expect(NotificationText.symbolName(kind) == symbol)
    }

    @Test("every kind is covered by the table")
    func allKinds() {
        #expect(Set(Self.symbolCases.compactMap(\.kind)) == Set(NotificationItem.Kind.allCases))
        #expect(NotificationItem.Kind.allCases.count == 11)
    }

    @Test("the conflict colour goes to the conflicts and to a slot open during an exam")
    func warnings() {
        let warning = NotificationItem.Kind.allCases.filter(NotificationText.isWarning)
        #expect(Set(warning) == [.conflict, .examConflict, .examSlotOpen])
        #expect(!NotificationText.isWarning(nil))
    }

    @Test("an exam row carries the exam id; the mark of the middleware makes a row of an unknown kind")
    func examAndUnknown() throws {
        func item(kind: Components.Schemas.Notification.kindPayload, _ data: [String: (any Sendable)?]) throws
            -> NotificationItem
        {
            NotificationItem(
                Components.Schemas.Notification(
                    id: 1, kind: kind, title: "t", body: "b",
                    data: .init(additionalProperties: try OpenAPIObjectContainer(unvalidatedValue: data)),
                    status: .sent, scheduled_for: Date(timeIntervalSince1970: 0),
                    created_at: Date(timeIntervalSince1970: 0)))
        }
        let reminder = try item(kind: .exam_reminder, ["exam_id": 7301])
        #expect(reminder.kind == .examReminder && reminder.examID == 7301 && reminder.unknownKind == nil)
        let open = try item(kind: .exam_slot_open, ["exam_id": 7301.0, "window_begin": "2026-10-08T07:00:00Z"])
        #expect(open.examID == 7301 && open.slotWindowBegin != nil)
        #expect(try item(kind: .exam_conflict, ["exam_id": "7301"]).examID == nil)
        let unknown = try item(kind: .daily_digest, ["app_unknown_kind": "weekly_report", "week": "2026-10-05"])
        #expect(unknown.kind == nil && unknown.unknownKind == "weekly_report")
        #expect(PushRoute(unknown) == nil && NotificationText.symbolName(unknown.kind) == "bell")
        let digest = try item(kind: .daily_digest, ["date": "2026-10-13"])
        #expect(digest.kind == .dailyDigest && digest.unknownKind == nil)
        #expect(
            NotificationText.lookupMessage(.notFound, route: .exam(id: 1)) == "This exam is no longer on the server.")
        #expect(
            NotificationText.lookupMessage(.notFound, route: .evaluation(id: 1))
                == "This evaluation is no longer on the server.")
        #expect(NotificationText.lookupMessage(.network, route: .exam(id: 1)) == APIFailure.network.message)
    }

    static let statusCases: [(status: NotificationItem.Status, word: String?)] = [
        (.sent, nil), (.pending, "Scheduled"), (.failed, "Failed"), (.cancelled, "Cancelled"),
    ]

    @Test("a status other than sent has a word", arguments: statusCases)
    func statuses(status: NotificationItem.Status, word: String?) {
        #expect(NotificationText.statusName(status) == word)
    }

    @Test("the time of a row is the hour and minute in the display zone")
    func time() {
        let date = Date(timeIntervalSince1970: 1_791_342_000)  // 2026-10-07T03:00:00Z = 12:00 KST
        let text = NotificationText.time(date, timeZone: Self.seoul, locale: Locale(identifier: "en_US"))
        #expect(text.replacing(/\s/, with: " ") == "12:00 PM")
    }

    @Test("rows are grouped by the local day they were due on, newest day first, the server's order within a day")
    func sections() throws {
        let items = try Self.page("notifications-page1").items + Self.page("notifications-page2").items
        let sections = NotificationSections.make(items: items, timeZone: Self.seoul)
        // 903 and 902 fall on Oct 7 KST, 901 (twice: both pages) on Oct 7 05:00 KST too, 900 on Oct 6 08:00 KST.
        #expect(sections.count == 2)
        #expect(sections[0].items.map(\.id) == [903, 902, 901, 901])
        #expect(sections[1].items.map(\.id) == [900])
        #expect(sections[0].day > sections[1].day)
        #expect(NotificationSections.make(items: [], timeZone: Self.seoul).isEmpty)
    }

    @Test("a 503 is the server saying it cannot, with its own words")
    func serviceUnavailable() {
        #expect(APIFailure.unexpected(status: 503) == .serviceUnavailable)
        #expect(APIFailure.unexpected(status: 500) == .unexpectedResponse(status: 500))
        #expect(APIFailure.unexpected(status: nil) == .unexpectedResponse(status: nil))
        #expect(APIFailure.serviceUnavailable.message.contains("cannot do this right now"))
    }
}
