import APIClient
import Foundation
import OpenAPIRuntime
import Testing
import os

@testable import SlotRemind

/// The server's record of this install (docs/app-ios.md §5.3) against a scripted server: what a report says, when
/// one goes out — login, foreground, a new token, a new permission — when the same one is not sent again, and the
/// unregistration before a logout.
@MainActor
@Suite("PushRegistrar")
struct PushRegistrarTests {
    nonisolated static let fixedNow = Date(timeIntervalSince1970: 1_791_342_000)
    nonisolated static let installID = "7a0c2f1e-3b9d-4c58-9e21-5f6a7b8c9d0e"
    nonisolated static let tokenData = Data((0..<32).map { UInt8(($0 * 37 + 11) % 256) })
    nonisolated static let description = DeviceDescription(
        appVersion: "0.1.0 (1)", osVersion: "iOS 27.0.0", timeZoneIdentifier: "Asia/Seoul")

    @MainActor
    final class Harness {
        let registrar: PushRegistrar
        let transport: FakeTransport
        private let clock: OSAllocatedUnfairLock<Date>
        let descriptions: OSAllocatedUnfairLock<DeviceDescription>

        init(responses: [FakeTransport.Scripted], environment: PushEnvironment = .sandbox) throws {
            transport = FakeTransport(responses)
            let client = Client(
                serverURL: try #require(URL(string: "https://api.example.com/v1")),
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [AuthMiddleware(token: { "fixture-session-token" }, onUnauthorized: { _ in })]
            )
            let clock = OSAllocatedUnfairLock(initialState: PushRegistrarTests.fixedNow)
            self.clock = clock
            let descriptions = OSAllocatedUnfairLock(initialState: PushRegistrarTests.description)
            self.descriptions = descriptions
            registrar = PushRegistrar(
                client: client, installID: PushRegistrarTests.installID, environment: environment,
                describeDevice: { descriptions.withLock { $0 } }, now: { clock.withLock { $0 } })
        }

        func advanceClock(by seconds: TimeInterval) {
            clock.withLock { $0 = $0.addingTimeInterval(seconds) }
        }

        func requests() async -> [String] {
            await transport.recorded.map { "\($0.method.rawValue) \($0.path ?? "")" }
        }

        /// The JSON body of the nth recorded request.
        func body(_ index: Int) async throws -> [String: Any] {
            let recorded = await transport.recorded
            let data = try #require(recorded[index].body)
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }
    }

    // MARK: - The report

    nonisolated static let reportCases: [(PushEnvironment, PushPermission, String?, Bool, String?)] = [
        (.sandbox, .authorized, "0b30", true, "sandbox"),
        (.production, .authorized, "0b30", true, "production"),
        (.sandbox, .denied, "0b30", false, "sandbox"),
        (.sandbox, .notDetermined, nil, false, "sandbox"),
        (.production, .denied, nil, false, "production"),
    ]

    @Test("the report maps the gateway, the permission and the token onto DeviceInput", arguments: reportCases)
    func report(
        environment: PushEnvironment, permission: PushPermission, tokenPrefix: String?, enabled: Bool, env: String?
    ) throws {
        let report = DeviceReport(
            token: tokenPrefix.map { $0 + String(repeating: "0", count: 60) }, environment: environment,
            permission: permission, appVersion: "0.1.0 (1)", osVersion: "iOS 27.0.0", timeZoneIdentifier: "Asia/Seoul")
        let input = report.input
        #expect(input.platform == .ios)
        #expect(input.push_enabled == enabled)
        #expect(input.push_env?.rawValue == env)
        #expect(input.push_token == report.token)
        #expect(input.app_version == "0.1.0 (1)" && input.os_version == "iOS 27.0.0" && input.timezone == "Asia/Seoul")
        #expect(report.tokenTail == (tokenPrefix == nil ? "none" : "0000"))
    }

    @Test("the token is sent as lowercase hex, and the permission maps provisional and ephemeral to granted")
    func encodings() {
        #expect(PushRegistrar.hex(Data([0x00, 0x0f, 0xab, 0xff])) == "000fabff")
        #expect(PushPermission(.authorized) == .authorized && PushPermission(.provisional) == .authorized)
        #expect(PushPermission(.ephemeral) == .authorized && PushPermission(.denied) == .denied)
        #expect(PushPermission(.notDetermined) == .notDetermined)
        #expect(PushPermission.authorized.isGranted && !PushPermission.denied.isGranted)
        #expect(PushEnvironment.current == .sandbox, "a Debug build registers for the sandbox gateway")
    }

    // MARK: - When the report goes out

    @Test("a login registers at once, without a token; the token and the permission each register again")
    func loginThenTokenThenPermission() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
            .json(status: 200, fixture: "device"),
        ])
        await harness.registrar.sessionStarted()
        await harness.registrar.tokenReceived(Self.tokenData)
        await harness.registrar.permissionChanged(.authorized)
        #expect(
            await harness.requests() == [
                "PUT /me/devices/\(Self.installID)", "PUT /me/devices/\(Self.installID)",
                "PUT /me/devices/\(Self.installID)",
            ])
        #expect(await harness.transport.recorded.first?.authorization == "Bearer fixture-session-token")
        let first = try await harness.body(0)
        #expect(first["platform"] as? String == "ios")
        #expect(first["push_token"] == nil, "no token yet: the key is left out")
        #expect(first["push_env"] as? String == "sandbox")
        #expect(first["push_enabled"] as? Bool == false)
        #expect(first["app_version"] as? String == "0.1.0 (1)")
        #expect(first["os_version"] as? String == "iOS 27.0.0")
        #expect(first["timezone"] as? String == "Asia/Seoul")
        let second = try await harness.body(1)
        #expect(second["push_token"] as? String == PushRegistrar.hex(Self.tokenData))
        #expect(second["push_enabled"] as? Bool == false)
        let third = try await harness.body(2)
        #expect(third["push_enabled"] as? Bool == true)
        #expect(await harness.registrar.token == PushRegistrar.hex(Self.tokenData))
        #expect(await harness.registrar.permission == .authorized)
    }

    @Test("the same report is not sent again within the hour, and is after it")
    func repeatInterval() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
        ])
        await harness.registrar.sessionStarted()
        await harness.registrar.foregrounded()
        await harness.registrar.permissionChanged(.notDetermined)
        await harness.registrar.tokenFailed(URLError(.notConnectedToInternet))
        harness.advanceClock(by: PushRegistrar.repeatInterval - 1)
        await harness.registrar.foregrounded()
        #expect(await harness.requests().count == 1, "nothing changed within the hour")
        harness.advanceClock(by: 2)
        await harness.registrar.foregrounded()
        #expect(await harness.requests().count == 2, "the hour is over")
    }

    @Test("a report the device describes differently — the zone changed — goes out at once")
    func descriptionChange() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
        ])
        await harness.registrar.sessionStarted()
        harness.descriptions.withLock { $0.timeZoneIdentifier = "Europe/Paris" }
        await harness.registrar.foregrounded()
        #expect(await harness.requests().count == 2)
        #expect(try await harness.body(1)["timezone"] as? String == "Europe/Paris")
    }

    @Test("a report that failed is sent again on the next occasion, within the hour")
    func failureIsRetried() async throws {
        let harness = try Harness(responses: [.networkFailure, .status(500), .json(status: 200, fixture: "device")])
        await harness.registrar.sessionStarted()
        await harness.registrar.foregrounded()
        await harness.registrar.foregrounded()
        await harness.registrar.foregrounded()
        #expect(await harness.requests().count == 3, "two failures, then the accepted one; the fourth is skipped")
    }

    @Test("nothing is sent while nobody is signed in; the token and the permission are kept for the login")
    func signedOut() async throws {
        let harness = try Harness(responses: [.json(status: 200, fixture: "device")])
        await harness.registrar.tokenReceived(Self.tokenData)
        await harness.registrar.permissionChanged(.authorized)
        await harness.registrar.foregrounded()
        #expect(await harness.requests().isEmpty)
        await harness.registrar.sessionStarted()
        let body = try await harness.body(0)
        #expect(body["push_token"] as? String == PushRegistrar.hex(Self.tokenData))
        #expect(body["push_enabled"] as? Bool == true)
    }

    @Test("the same token again is nothing new")
    func sameToken() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
        ])
        await harness.registrar.sessionStarted()
        await harness.registrar.tokenReceived(Self.tokenData)
        await harness.registrar.tokenReceived(Self.tokenData)
        #expect(await harness.requests().count == 2, "the login and the token; the token again changes nothing")
    }

    // MARK: - Unregistering

    @Test("unregistering sends DELETE and forgets the report, so the next login registers again at once")
    func unregister() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .status(204), .json(status: 200, fixture: "device"),
        ])
        await harness.registrar.sessionStarted()
        #expect(await harness.registrar.unregister() == nil)
        await harness.registrar.sessionStarted()
        #expect(
            await harness.requests() == [
                "PUT /me/devices/\(Self.installID)", "DELETE /me/devices/\(Self.installID)",
                "PUT /me/devices/\(Self.installID)",
            ])
    }

    nonisolated static let unregisterFailureCases: [(FakeTransport.Scripted, APIFailure)] = [
        (.networkFailure, .network),
        (.status(500), .unexpectedResponse(status: 500)),
    ]

    @Test("an unregistration that fails says so and is not retried", arguments: unregisterFailureCases)
    func unregisterFails(response: FakeTransport.Scripted, expected: APIFailure) async throws {
        let harness = try Harness(responses: [response])
        #expect(await harness.registrar.unregister() == expected)
        await harness.registrar.foregrounded()
        #expect(await harness.requests().count == 1, "signed out by the unregistration: no report")
    }

    @Test("a session that ended without unregistering registers again at the next login")
    func sessionEnded() async throws {
        let harness = try Harness(responses: [
            .json(status: 200, fixture: "device"), .json(status: 200, fixture: "device"),
        ])
        await harness.registrar.sessionStarted()
        await harness.registrar.sessionEnded()
        await harness.registrar.foregrounded()
        #expect(await harness.requests().count == 1)
        await harness.registrar.sessionStarted()
        #expect(await harness.requests().count == 2)
    }
}
