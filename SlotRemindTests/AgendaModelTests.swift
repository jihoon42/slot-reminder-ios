import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The generated schemas → `Model` conversion (docs/app-ios.md §6) against the synthetic fixture, which has
/// every item kind, an invisible corrector, an evaluation without a project and both ways the server can
/// leave a nullable field out (key absent, as Go's `omitempty` writes it, and an explicit `null`).
@Suite("Agenda model")
struct AgendaModelTests {
    static func decodeAgenda(_ fixture: String = "agenda") throws -> Agenda {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try LenientISO8601DateTranscoder().decode(text)
        }
        let schema = try decoder.decode(Components.Schemas.Agenda.self, from: Fixtures.data(fixture))
        return Agenda(schema)
    }

    /// A fixture instant; a typo shows up as `.distantPast` in the failing comparison.
    static func instant(_ text: String) -> Date {
        (try? LenientISO8601DateTranscoder().decode(text)) ?? .distantPast
    }

    @Test("decodes every item kind in the server's order")
    func kinds() throws {
        let agenda = try Self.decodeAgenda()
        #expect(agenda.from == Self.instant("2026-09-27T15:00:00Z"))
        #expect(agenda.to == Self.instant("2026-10-25T15:00:00Z"))
        #expect(agenda.lastSyncAt == Self.instant("2026-10-07T02:55:00Z"))
        #expect(
            agenda.items.map(\.kind) == [
                .evaluation, .classOccurrence, .evaluation, .event, .slotWindow, .slotWindow, .classOccurrence,
                .evaluation, .event, .event, .evaluation, .event, .slotWindow, .slotWindow,
            ]
        )
        #expect(Set(agenda.items.map(\.id)).count == agenda.items.count, "ids must be unique within an agenda")
    }

    @Test("keeps the class fields, with and without colour and location")
    func classes() throws {
        let classes = try Self.decodeAgenda().items.compactMap { item -> ClassOccurrence? in
            if case .classOccurrence(let occurrence) = item { return occurrence }
            return nil
        }
        #expect(classes.count == 2)
        #expect(classes[0].itemID == 11)
        #expect(classes[0].timetableID == 1)
        #expect(classes[0].title == "운영체제")
        #expect(classes[0].color == "#C9E6F8")
        #expect(classes[0].location == "B101")
        #expect(classes[1].color == nil)
        #expect(classes[1].location == nil)
        #expect(AgendaItem.classOccurrence(classes[0]).id == "class:11:1791158400")
    }

    @Test("keeps the evaluation fields the server may hide or leave unknown")
    func evaluations() throws {
        let evaluations = try Self.decodeAgenda().items.compactMap { item -> Evaluation? in
            if case .evaluation(let evaluation) = item { return evaluation }
            return nil
        }
        #expect(evaluations.map(\.id) == [9004, 9001, 9002, 9003])

        let completed = evaluations[0]
        #expect(completed.status == .completed)
        #expect(completed.role == .corrected)
        #expect(completed.finalMark == 100)
        #expect(completed.flagName == "Ok")
        #expect(completed.filledAt != nil)
        #expect(completed.project?.slug == "libft")

        let corrector = evaluations[1]
        #expect(corrector.role == .corrector)
        #expect(corrector.status == .scheduled)
        #expect(corrector.durationSeconds == 1800)
        #expect(corrector.project == Evaluation.Project(id: 1327, name: "Philosophers", slug: "philosophers"))
        #expect(corrector.team == Evaluation.Team(id: 8001, name: "user03's group"))
        #expect(corrector.correctorLogin == "user01")
        #expect(corrector.correctedLogins == ["user03"])
        #expect(corrector.conflicts.count == 1)
        #expect(corrector.conflicts[0].kind == .classOccurrence)
        #expect(corrector.conflicts[0].id == 11)
        #expect(corrector.conflicts[0].title == "운영체제")
        #expect(AgendaItem.evaluation(corrector).hasConflict)

        let invisible = evaluations[2]
        #expect(invisible.correctorLogin == nil, "key absent → nil")
        #expect(invisible.project == nil, "key absent → nil")
        #expect(invisible.team == Evaluation.Team(id: 8002, name: nil), "explicit null → nil")
        #expect(invisible.conflicts.isEmpty)
        #expect(!AgendaItem.evaluation(invisible).hasConflict)

        let cancelled = evaluations[3]
        #expect(cancelled.status == .cancelled)
        #expect(cancelled.correctorLogin == nil, "explicit null → nil")
        #expect(cancelled.cancelledAt == Self.instant("2026-10-06T09:00:00Z"))
    }

    @Test("keeps events, all-day flag and memo")
    func events() throws {
        let events = try Self.decodeAgenda().items.compactMap { item -> PersonalEvent? in
            if case .event(let event) = item { return event }
            return nil
        }
        #expect(events.map(\.id) == [201, 203, 202, 204])
        #expect(events[0].memo == "정기 검진")
        #expect(events[0].color == "#FBD5DC")
        #expect(events[0].isAllDay == false)
        #expect(events[2].isAllDay)
        #expect(AgendaItem.event(events[2]).isAllDay)
        #expect(events[2].location == nil)
        #expect(AgendaItem.event(events[0]).id == "event:201")
    }

    @Test("keeps slot windows with the server's conflicts")
    func slotWindows() throws {
        let windows = try Self.decodeAgenda().items.compactMap { item -> SlotWindow? in
            if case .slotWindow(let window) = item { return window }
            return nil
        }
        #expect(windows.map(\.chunkCount) == [4, 4, 6, 4])
        #expect(windows[0].conflicts.count == 1)
        #expect(windows[0].conflicts[0].kind == .event)
        #expect(windows[0].conflicts[0].id == 201)
        #expect(AgendaItem.slotWindow(windows[0]).hasConflict)
        #expect(AgendaItem.slotWindow(windows[0]).isIntraItem)
        #expect(AgendaItem.slotWindow(windows[0]).id == "slot_window:1791266400")
        #expect(windows[1].conflicts.isEmpty)
    }

    @Test("an empty agenda without last_sync_at (demo) decodes")
    func emptyAgenda() throws {
        let agenda = try Self.decodeAgenda("agenda-empty")
        #expect(agenda.items.isEmpty)
        #expect(agenda.lastSyncAt == nil)
    }

    @Test(
        "converts the sync status",
        arguments: [
            ("sync-requested", SyncStatus.PausedReason?.none, true, 0),
            ("sync-not-requested", nil, false, 0),
            ("sync-paused", .tokenInvalid, false, 3),
        ]
    )
    func syncStatus(fixture: String, paused: SyncStatus.PausedReason?, requested: Bool, failures: Int) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            return try LenientISO8601DateTranscoder().decode(text)
        }
        let schema = try decoder.decode(Components.Schemas.SyncStatus.self, from: Fixtures.data(fixture))
        let status = SyncStatus(schema)
        #expect(status.pausedReason == paused)
        #expect(status.requested == requested)
        #expect(status.consecutiveFailures == failures)
        #expect(status.lastSuccessAt != nil)
    }
}
