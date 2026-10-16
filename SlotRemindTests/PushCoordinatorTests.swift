import APIClient
import Foundation
import OpenAPIRuntime
import Testing
import os

@testable import SlotRemind

/// Push as the screens see it (docs/app-ios.md §5.3): the registrar is driven by the session and the scene, the
/// permission is read and offered once, a tapped notification waits as a route, and a notification in the
/// foreground is counted for the screens.
@MainActor
@Suite("PushCoordinator")
struct PushCoordinatorTests {
    static let user = SessionStoreTests.cachedUser
    static let other = AgendaStoreTests.demo

    @MainActor
    final class Harness {
        let coordinator: PushCoordinator
        let transport: FakeTransport
        let permissions: FakeNotificationPermissions
        let defaults: UserDefaults
        let registrations = OSAllocatedUnfairLock(initialState: 0)
        private let suite: String

        init(
            responses: [FakeTransport.Scripted], permission: PushPermission = .notDetermined, grants: Bool = true,
            asked: Bool = false, suite: String = "PushCoordinatorTests.\(UUID().uuidString)"
        ) throws {
            self.suite = suite
            defaults = try #require(UserDefaults(suiteName: suite))
            defaults.set(asked, forKey: PushCoordinator.askedKey)
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })]
            )
            let registrar = PushRegistrar(
                client: client, installID: PushRegistrarTests.installID,
                describeDevice: { PushRegistrarTests.description })
            permissions = FakeNotificationPermissions(permission, grants: grants)
            let registrations = registrations
            coordinator = PushCoordinator(
                registrar: registrar, permissions: permissions, defaults: defaults,
                remoteRegistration: { registrations.withLock { $0 += 1 } })
        }

        deinit {
            UserDefaults(suiteName: suite)?.removePersistentDomain(forName: suite)
        }

        /// The requests so far, once there are at least `count` of them (the registrar works in tasks of its own).
        func requests(atLeast count: Int) async -> [String] {
            for _ in 0..<200 where await transport.recorded.count < count {
                try? await Task.sleep(for: .milliseconds(10))
            }
            return await transport.recorded.map { "\($0.method.rawValue) \($0.path ?? "")" }
        }
    }

    static let put = "PUT /me/devices/\(PushRegistrarTests.installID)"

    @Test("a restored session in the foreground asks for the token, reads the permission and registers")
    func foregroundWithSession() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "device")])
        harness.coordinator.foregrounded(user: Self.user)
        #expect(await harness.requests(atLeast: 1) == [Self.put])
        #expect(harness.registrations.withLock { $0 } == 1)
        #expect(await eventually { harness.coordinator.permission == .notDetermined })
        // Back to the foreground: the token is asked for again; the registrar decides whether to send.
        harness.coordinator.foregrounded(user: Self.user)
        #expect(harness.registrations.withLock { $0 } == 2)
        try await Task.sleep(for: .milliseconds(50))
        #expect(await harness.requests(atLeast: 1).count == 1, "the same report within the hour")
    }

    @Test("a login registers; a logout ends the session; another account registers again")
    func sessionChanges() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
        ])
        harness.coordinator.foregrounded(user: nil)
        try await Task.sleep(for: .milliseconds(30))
        #expect(await harness.transport.recorded.isEmpty, "nobody signed in")
        #expect(harness.registrations.withLock { $0 } == 0)
        harness.coordinator.sessionUserChanged(from: nil, to: Self.user)
        #expect(await harness.requests(atLeast: 1).count == 1)
        harness.coordinator.sessionUserChanged(from: Self.user, to: Self.user)
        try await Task.sleep(for: .milliseconds(30))
        #expect(await harness.transport.recorded.count == 1, "a refreshed profile of the same user is nothing new")
        harness.coordinator.sessionUserChanged(from: Self.user, to: Self.other)
        #expect(await harness.requests(atLeast: 2).count == 2, "another account: registered again")
        harness.coordinator.sessionUserChanged(from: Self.other, to: nil)
        harness.coordinator.foregrounded(user: nil)
        try await Task.sleep(for: .milliseconds(30))
        #expect(await harness.transport.recorded.count == 2, "signed out: nothing")
    }

    @Test("the token and its failure go to the registrar, which sends the token with the next report")
    func token() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
        ])
        harness.coordinator.sessionUserChanged(from: nil, to: Self.user)
        _ = await harness.requests(atLeast: 1)
        harness.coordinator.tokenReceived(PushRegistrarTests.tokenData)
        _ = await harness.requests(atLeast: 2)
        let recorded = await harness.transport.recorded
        let body = try JSONSerialization.jsonObject(with: try #require(recorded[1].body)) as? [String: Any]
        #expect(body?["push_token"] as? String == PushRegistrar.hex(PushRegistrarTests.tokenData))
        harness.coordinator.tokenFailed(URLError(.notConnectedToInternet))
        try await Task.sleep(for: .milliseconds(30))
        #expect(await harness.transport.recorded.count == 2, "the token from before stays: nothing new to send")
    }

    // MARK: - The permission

    @Test("the offer is made once the first agenda is in and nobody has decided, and turning on asks the system")
    func offerThenTurnOn() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
        ])
        harness.coordinator.agendaReadyChanged(true)
        #expect(!harness.coordinator.isOfferingPermission, "nobody is signed in, and the permission is not read")
        harness.coordinator.foregrounded(user: Self.user)
        #expect(await eventually { harness.coordinator.isOfferingPermission })
        await harness.coordinator.requestPermission()
        #expect(!harness.coordinator.isOfferingPermission)
        #expect(harness.coordinator.permission == .authorized)
        #expect(harness.defaults.bool(forKey: PushCoordinator.askedKey))
        #expect(await harness.permissions.status() == .authorized)
        #expect(harness.registrations.withLock { $0 } == 2, "the token is asked for again once it may be delivered")
        let requests = await harness.requests(atLeast: 2)
        #expect(requests == [Self.put, Self.put], "the permission went to the server")
        harness.coordinator.agendaReadyChanged(false)
        harness.coordinator.agendaReadyChanged(true)
        #expect(!harness.coordinator.isOfferingPermission, "once")
    }

    @Test("Not now closes the sheet for good; a denied permission is reported but never offered")
    func notNowAndDenied() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "device")])
        harness.coordinator.foregrounded(user: Self.user)
        harness.coordinator.agendaReadyChanged(true)
        #expect(await eventually { harness.coordinator.isOfferingPermission })
        harness.coordinator.declinePermission()
        #expect(!harness.coordinator.isOfferingPermission && harness.defaults.bool(forKey: PushCoordinator.askedKey))
        #expect(harness.coordinator.permission == .notDetermined, "the system was not asked")
        await harness.coordinator.refreshPermission()
        #expect(!harness.coordinator.isOfferingPermission)

        // Denied: never offered, and reported as not enabled — by the login's report and, when the permission is
        // read after it, by one more (the two run side by side, so either may go first).
        let denied = try Harness(
            responses: [.json(status: 200, fixture: "device"), .json(status: 200, fixture: "device")],
            permission: .denied)
        denied.coordinator.foregrounded(user: Self.user)
        denied.coordinator.agendaReadyChanged(true)
        #expect(await eventually { denied.coordinator.permission == .denied })
        #expect(!denied.coordinator.isOfferingPermission)
        let requests = await denied.requests(atLeast: 1)
        #expect(!requests.isEmpty && requests.allSatisfy { $0 == Self.put })
        for recorded in await denied.transport.recorded {
            let body = try JSONSerialization.jsonObject(with: try #require(recorded.body)) as? [String: Any]
            #expect(body?["push_enabled"] as? Bool == false)
        }
    }

    @Test("an install that was asked before is not asked again, whatever the agenda does")
    func askedBefore() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "device")], asked: true)
        harness.coordinator.foregrounded(user: Self.user)
        harness.coordinator.agendaReadyChanged(true)
        #expect(await eventually { harness.coordinator.permission == .notDetermined })
        #expect(!harness.coordinator.isOfferingPermission)
    }

    // MARK: - Notifications

    @Test("a tapped notification waits as a route and brings its tab up; the next tap replaces it")
    func opened() throws {
        let harness = try Harness(responses: [])
        #expect(harness.coordinator.takePendingRoute(for: .week) == nil)
        harness.coordinator.opened(PushNotice(kind: .evaluationReminder, route: .evaluation(id: 7)))
        #expect(harness.coordinator.pendingRoute == .evaluation(id: 7))
        #expect(harness.coordinator.weekTabRequests == 1 && harness.coordinator.homeTabRequests == 0)
        #expect(harness.coordinator.takePendingRoute(for: .home) == nil, "the Home tab leaves the Week tab's route")
        harness.coordinator.opened(PushNotice(kind: .intraTokenInvalid, route: .login))
        #expect(harness.coordinator.pendingRoute == .login && harness.coordinator.weekTabRequests == 2)
        #expect(harness.coordinator.takePendingRoute(for: .week) == .login)
        #expect(harness.coordinator.pendingRoute == nil && harness.coordinator.takePendingRoute(for: .week) == nil)
        // An exam's route is the Home tab's (1.1).
        harness.coordinator.opened(PushNotice(kind: .examReminder, route: .exam(id: 5)))
        #expect(harness.coordinator.homeTabRequests == 1 && harness.coordinator.weekTabRequests == 2)
        #expect(harness.coordinator.takePendingRoute(for: .week) == nil)
        #expect(harness.coordinator.takePendingRoute(for: .home) == .exam(id: 5))
        #expect(harness.coordinator.pendingRoute == nil)
    }

    @Test("the widget's link is taken like a tapped notification: a route the Week tab picks up")
    func openRoute() throws {
        let harness = try Harness(responses: [])
        let day = PushRoute.day(LocalDate(year: 2026, month: 10, day: 8))
        harness.coordinator.open(day)
        #expect(harness.coordinator.pendingRoute == day)
        #expect(harness.coordinator.weekTabRequests == 1 && harness.coordinator.homeTabRequests == 0)
        #expect(harness.coordinator.takePendingRoute(for: .home) == nil)
        #expect(harness.coordinator.takePendingRoute(for: .week) == day)
        #expect(harness.coordinator.pendingRoute == nil)
    }

    @Test("a notification in the foreground is counted, the same one twice being two")
    func received() throws {
        let harness = try Harness(responses: [])
        let notice = PushNotice(kind: .slotReminder, route: .week)
        harness.coordinator.received(notice)
        harness.coordinator.received(notice)
        #expect(harness.coordinator.foregroundNotice == .init(serial: 2, notice: notice))
    }
}
