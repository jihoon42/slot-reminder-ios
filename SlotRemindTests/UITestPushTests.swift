import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The `-uiTesting` server's part of push (docs/app-ios.md §9): the launch arguments, the device registrations
/// with the server's checks, and the payload a fake tap carries.
@MainActor
@Suite("UITestTransport · push")
struct UITestPushTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// Wednesday 2026-10-07 12:00 KST.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    @Test("the push arguments are read: the prompt, and the kind of a tapped notification")
    func arguments() {
        let options = UITestOptions(arguments: [
            "-uiTesting", "-uiTestSignedIn", "-uiTestPushPrompt", "-uiTestOpenPush", "slot_reminder",
        ])
        #expect(options.startsSignedIn && options.showsPushPrompt && options.openPush == "slot_reminder")
        #expect(!UITestOptions(arguments: ["-uiTesting"]).showsPushPrompt)
        #expect(UITestOptions(arguments: ["-uiTesting", "-uiTestOpenPush"]).openPush == nil)
    }

    @Test("a registration is kept per account and answered as a device; the server's checks refuse what it would")
    func devices() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let student = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        let demo = try SampleAgendaTests.client(transport, token: UITestTransport.demoSessionToken)
        let installID = "7a0c2f1e-3b9d-4c58-9e21-5f6a7b8c9d0e"
        let token = PushRegistrar.hex(UITestTransport.pushToken)
        var input = Components.Schemas.DeviceInput(
            platform: .ios, push_token: token, push_env: .sandbox, push_enabled: true, app_version: "0.1.0 (1)",
            os_version: "iOS 27.0.0", timezone: "Asia/Seoul")
        let device = try await student.registerDevice(.init(path: .init(installId: installID), body: .json(input)))
            .ok.body.json
        #expect(device.value1 == input && device.value2.install_id == installID && device.value2.invalidated_at == nil)
        #expect(transport.registeredDevices(isDemo: false)[installID] == input)
        #expect(transport.registeredDevices(isDemo: true).isEmpty, "the demo account has none")

        // An iOS token without its gateway, a gateway on Android, a zone that is not a zone.
        input.push_env = nil
        let noEnv = try await student.registerDevice(.init(path: .init(installId: installID), body: .json(input)))
            .badRequest.body.json
        #expect(APIFailure(noEnv) == .validation(["push_env": "required"]))
        var android = input
        android.platform = .android
        android.push_env = .production
        let androidEnv = try await demo.registerDevice(.init(path: .init(installId: installID), body: .json(android)))
            .badRequest.body.json
        #expect(APIFailure(androidEnv) == .validation(["push_env": "must be null for android"]))
        var badZone = input
        badZone.push_env = .sandbox
        badZone.timezone = "Mars/Olympus"
        let zone = try await student.registerDevice(.init(path: .init(installId: installID), body: .json(badZone)))
            .badRequest.body.json
        #expect(APIFailure(zone) == .validation(["timezone": "must be an IANA zone name like Asia/Seoul"]))
        #expect(
            transport.registeredDevices(isDemo: false)[installID]?.push_env == .sandbox,
            "the refused ones changed nothing")

        // Without a token no gateway is needed; unregistering forgets the install and is a 204 either way.
        let tokenless = Components.Schemas.DeviceInput(platform: .ios, push_enabled: false)
        _ = try await student.registerDevice(.init(path: .init(installId: installID), body: .json(tokenless))).ok
        #expect(transport.registeredDevices(isDemo: false)[installID] == tokenless)
        _ = try await student.unregisterDevice(.init(path: .init(installId: installID))).noContent
        #expect(transport.registeredDevices(isDemo: false).isEmpty)
        _ = try await student.unregisterDevice(.init(path: .init(installId: installID))).noContent
    }

    @Test("a fake tap points at what the server has: this week's evaluation, next week's Tuesday window, next Monday")
    func pushNotice() throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let thisWeek = TimeRules.weekStart(containing: Self.now, in: Self.seoul)
        let nextWeek = TimeRules.weekStart(thisWeek, offsetBy: 1, in: Self.seoul)
        let reminder = try #require(transport.pushNotice(kind: "eval_reminder"))
        #expect(reminder.kind == .evaluationReminder)
        #expect(reminder.route == .evaluation(id: transport.notificationEvaluations.cached))
        #expect(
            transport.pushNotice(kind: "conflict")?.route == .evaluation(id: transport.notificationEvaluations.cached))
        let window = SampleAgenda.tuesdayWindow(
            weekStart: nextWeek, originHour: transport.originHour, timeZone: Self.seoul)
        #expect(transport.pushNotice(kind: "slot_reminder")?.route == .slotWindow(begin: window.begin, end: window.end))
        #expect(window.begin > Self.now, "always ahead: something of it can be booked")
        #expect(transport.pushNotice(kind: "daily_digest")?.route == .day(LocalDate(nextWeek, in: Self.seoul)))
        #expect(transport.pushNotice(kind: "intra_token_invalid")?.route == .login)
        #expect(transport.pushNotice(kind: "weekly_report") == nil)
        // The exam kinds (1.1) point at next week's Friday exam, which is ahead and in the Home tab's range.
        let exam = SampleExams.examID(weekStart: nextWeek)
        #expect(transport.notificationExam == exam)
        for kind in ["exam_reminder", "exam_conflict", "exam_slot_open"] {
            #expect(transport.pushNotice(kind: kind)?.route == .exam(id: exam), "\(kind)")
        }
        #expect(transport.pushNotice(kind: "exam_reminder")?.kind == .examReminder)
        #expect(
            SampleExams.bounds(weekStart: nextWeek, originHour: transport.originHour, timeZone: Self.seoul).lowerBound
                > Self.now)
        let range = HomeStore.examRange(now: Self.now, timeZone: Self.seoul)
        #expect(
            SampleExams.bounds(weekStart: nextWeek, originHour: transport.originHour, timeZone: Self.seoul).upperBound
                < range.upperBound)
        // The window is the one the agenda serves for that week.
        let agenda = SampleAgenda.agenda(
            from: nextWeek, to: TimeRules.weekStart(nextWeek, offsetBy: 1, in: Self.seoul), now: Self.now,
            originHour: transport.originHour, timeZone: Self.seoul, lastSyncAt: nil
        ).items.map(AgendaItem.init)
        #expect(Router.slotWindow(overlapping: window.begin, window.end, in: agenda)?.beginAt == window.begin)
    }
}
