import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The settings store (docs/app-ios.md §6) against a scripted server: the load, the saves — one PUT with the whole
/// object for the changes of half a second — and what a save that fails does to the screen.
@MainActor
@Suite("SettingsStore")
struct SettingsStoreTests {
    @MainActor
    final class Harness {
        let store: SettingsStore
        let transport: FakeTransport

        init(responses: [FakeTransport.Scripted], saveDelay: Duration = .milliseconds(30)) throws {
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })]
            )
            store = SettingsStore(client: client, saveDelay: saveDelay)
        }

        func paths() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path?.split(separator: "?").first ?? "")" }
        }

        /// The JSON body of the nth recorded request.
        func body(_ index: Int) async throws -> [String: Any] {
            let recorded = await transport.recorded
            let data = try #require(recorded[index].body)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }

        /// Loaded, as every change test starts.
        func loaded() async throws -> Harness {
            await store.load()
            #expect(store.loadState == .loaded)
            return self
        }
    }

    // MARK: - Loading

    @Test("the settings are read with the token and converted")
    func load() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "settings")])
        #expect(harness.store.loadState == .idle && harness.store.settings == nil)
        await harness.store.load()
        #expect(harness.store.loadState == .loaded)
        #expect(harness.store.settings == .defaults)
        #expect(await harness.paths() == ["GET /me/settings"])
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")
    }

    @Test("a load that fails says so and keeps what was there")
    func loadFailure() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "settings"), .networkFailure])
        await harness.store.load()
        await harness.store.load()
        #expect(harness.store.loadState == .failed(.network))
        #expect(harness.store.settings == .defaults, "the first load's settings stay")
    }

    // MARK: - Saving

    @Test("a change shows at once and goes out as one PUT with the whole object; the server's answer is what stays")
    func saveWhole() async throws {
        let harness = try await Harness(responses: [
            .json(status: 200, fixture: "settings"), .json(status: 200, fixture: "settings-saved"),
        ]).loaded()
        harness.store.update(.kinds) { $0.notifyEvaluationCreated = false }
        #expect(harness.store.settings?.notifyEvaluationCreated == false, "shown before the server answers")
        #expect(harness.store.isSaving)
        try await Task.sleep(for: .milliseconds(200))
        #expect(await harness.paths() == ["GET /me/settings", "PUT /me/settings"])
        let body = try await harness.body(1)
        #expect(
            Set(body.keys) == [
                "eval_reminder_leads", "slot_reminder_leads", "notify_eval_created", "notify_eval_cancelled",
                "notify_conflict",
            ],
            "the whole object, with off things absent: \(body.keys.sorted())")
        #expect(body["notify_eval_created"] as? Bool == false && body["notify_conflict"] as? Bool == true)
        #expect(body["eval_reminder_leads"] as? [Int] == [1440, 60, 15])
        // The fixture's answer stands in for the canonical form the server stores.
        #expect(harness.store.settings?.evaluationLeads == [1440, 120, 60, 15])
        #expect(harness.store.settings?.dailyDigestMinute == 480)
        #expect(harness.store.settings?.quietHours == QuietHours(startMinute: 1380, endMinute: 480))
        #expect(!harness.store.isSaving && harness.store.saveFailure == nil)
    }

    @Test("changes within the delay go in one PUT; leads are sent descending and unique")
    func batching() async throws {
        let harness = try await Harness(responses: [
            .json(status: 200, fixture: "settings"), .json(status: 200, fixture: "settings-saved"),
        ]).loaded()
        harness.store.update(.evaluationLeads) { $0.evaluationLeads = [15, 120, 1440, 60, 60] }
        harness.store.update(.kinds) { $0.notifyEvaluationCreated = false }
        harness.store.update(.dailyDigest) { $0.dailyDigestMinute = 480 }
        #expect(harness.store.settings?.evaluationLeads == [1440, 120, 60, 15], "normalized as it is shown")
        try await Task.sleep(for: .milliseconds(200))
        #expect(await harness.paths() == ["GET /me/settings", "PUT /me/settings"], "one PUT for three changes")
        let body = try await harness.body(1)
        #expect(body["eval_reminder_leads"] as? [Int] == [1440, 120, 60, 15])
        #expect(body["notify_eval_created"] as? Bool == false)
        #expect(body["daily_digest_minute"] as? Int == 480)
    }

    @Test("flush sends what is waiting without the delay")
    func flush() async throws {
        let harness = try await Harness(
            responses: [.json(status: 200, fixture: "settings"), .json(status: 200, fixture: "settings-saved")],
            saveDelay: .seconds(10)
        ).loaded()
        harness.store.update(.quietHours) { $0.quietHours = .standard }
        await harness.store.flush()
        #expect(await harness.paths() == ["GET /me/settings", "PUT /me/settings"])
        let body = try await harness.body(1)
        #expect((body["quiet_hours"] as? [String: Any])?["start_minute"] as? Int == 1380)
        #expect(!harness.store.isSaving)
        await harness.store.flush()
        #expect(await harness.paths().count == 2, "nothing waiting: nothing sent")
    }

    @Test("a 400 puts the last saved values back and is said under the section it came from")
    func refused() async throws {
        let harness = try await Harness(responses: [
            .json(status: 200, fixture: "settings"), .json(status: 400, fixture: "error-settings-validation"),
        ]).loaded()
        harness.store.update(.quietHours) { $0.quietHours = QuietHours(startMinute: 600, endMinute: 600) }
        await harness.store.flush()
        #expect(harness.store.settings == .defaults, "back to what the server has")
        #expect(harness.store.saveFailure?.sections == [.quietHours])
        #expect(
            harness.store.saveFailure?.failure
                == .validation(["quiet_hours": "start and end must differ (omit quiet_hours to turn it off)"]))
        #expect(!harness.store.isSaving)
    }

    @Test("offline, the change is not kept either and the line says offline")
    func offline() async throws {
        let harness = try await Harness(responses: [.json(status: 200, fixture: "settings"), .networkFailure]).loaded()
        harness.store.update(.kinds) { $0.notifyConflict = false }
        harness.store.update(.slotLeads) { $0.slotLeads = [] }
        await harness.store.flush()
        #expect(harness.store.settings == .defaults)
        #expect(harness.store.saveFailure == .init(failure: .network, sections: [.kinds, .slotLeads]))
        // The next change clears the line.
        harness.store.update(.kinds) { $0.notifyConflict = false }
        #expect(harness.store.saveFailure == nil)
    }

    @Test("a change made while a save is out is kept and goes with the next save")
    func changeDuringSave() async throws {
        let gate = GatedTransport(
            FakeTransport([
                .json(status: 200, fixture: "settings-saved"), .json(status: 200, fixture: "settings-saved"),
            ]))
        let client = Client(
            serverURL: try #require(URL(string: "https://api.example.com/v1")),
            configuration: APIClientFactory.configuration, transport: gate,
            middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })])
        let store = SettingsStore(client: client, saveDelay: .milliseconds(10))
        await gate.open()
        await store.load()
        await gate.close()
        store.update(.kinds) { $0.notifyEvaluationCreated = false }
        let saving = Task { await store.flush() }
        try await Task.sleep(for: .milliseconds(50))
        store.update(.kinds) { $0.notifyConflict = false }
        await gate.open()
        await saving.value
        #expect(store.settings?.notifyConflict == false, "not overwritten by the first save's answer")
        await store.flush()
        #expect(store.settings?.notifyConflict == true, "the fixture's canonical answer, once it is the last word")
    }

    @Test("a logout forgets everything and drops a save still out; the same user's new profile forgets nothing")
    func reset() async throws {
        let harness = try await Harness(responses: [.json(status: 200, fixture: "settings")], saveDelay: .seconds(10))
            .loaded()
        harness.store.update(.kinds) { $0.notifyConflict = false }
        harness.store.sessionUserChanged(from: AgendaStoreTests.user, to: AgendaStoreTests.user)
        #expect(harness.store.settings != nil)
        harness.store.sessionUserChanged(from: AgendaStoreTests.user, to: nil)
        #expect(harness.store.settings == nil && harness.store.loadState == .idle && !harness.store.isSaving)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await harness.paths() == ["GET /me/settings"], "the scheduled save was dropped")
        harness.store.update(.kinds) { $0.notifyConflict = false }
        #expect(harness.store.settings == nil, "nothing to change before a load")
    }
}

extension GatedTransport {
    /// Holds the requests to come until `open()`.
    func close() {
        isOpen = false
    }
}
