import APIClient
import Foundation
import OpenAPIRuntime
import os

/// Which APNs gateway this build's tokens belong to (docs/app-ios.md §5.3): a Debug build runs under the
/// development entitlement and gets sandbox tokens; TestFlight and the App Store are signed for production.
enum PushEnvironment: String, Equatable, Sendable {
    case sandbox
    case production

    static var current: PushEnvironment {
        #if DEBUG
            .sandbox
        #else
            .production
        #endif
    }
}

/// What the server is told about this install, as values (`DeviceInput`, docs/app-ios.md §5.3). The registration
/// goes out again when one of these changed, or an hour has passed since the same report was accepted.
struct DeviceReport: Equatable, Sendable {
    /// The APNs token as lowercase hex; nil until APNs answered, and when it would not.
    var token: String?
    var environment: PushEnvironment
    var permission: PushPermission
    var appVersion: String
    var osVersion: String
    var timeZoneIdentifier: String

    /// The body of `registerDevice`. Without a token the server keeps a device that gets no push — the history
    /// still lists what it would have sent — and a token always comes with the gateway it belongs to.
    var input: Components.Schemas.DeviceInput {
        .init(
            platform: .ios, push_token: token, push_env: .init(rawValue: environment.rawValue),
            push_enabled: permission.isGranted, app_version: appVersion, os_version: osVersion,
            timezone: timeZoneIdentifier)
    }

    /// The last four digits of the token: enough to tell two apart in a log, nothing to send a push with.
    var tokenTail: String {
        token.map(Self.tail(of:)) ?? "none"
    }

    static func tail(of token: String) -> String {
        String(token.suffix(4))
    }
}

/// What the report takes from the system at the time it is sent; a closure so that tests pin it.
struct DeviceDescription: Equatable, Sendable {
    var appVersion: String
    var osVersion: String
    var timeZoneIdentifier: String

    /// The running app: its version and build, the iOS version, the device's zone.
    static func current() -> DeviceDescription {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return DeviceDescription(
            appVersion: "\(AppConfiguration.version) (\(AppConfiguration.build))",
            osVersion: "iOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            timeZoneIdentifier: TimeZone.current.identifier)
    }
}

/// Keeps the server's record of this install up to date (docs/app-ios.md §5.3): `registerDevice` with the APNs
/// token, the permission and the device's zone after a login, on every return to the foreground, and whenever the
/// token or the permission changes; `unregisterDevice` before a logout or the account's deletion. The same report
/// is not sent twice within an hour. Nothing here is kept on disk: a relaunch registers again.
///
/// The token and the permission arrive from the app delegate and the permission reader through
/// `PushCoordinator`; this actor only knows whether a session is in use. Only the token's last four digits are
/// ever logged.
actor PushRegistrar {
    /// How long the same report is not sent again.
    nonisolated static let repeatInterval: TimeInterval = 3600

    nonisolated let installID: String
    private let client: Client
    private let environment: PushEnvironment
    private let describeDevice: @Sendable () -> DeviceDescription
    private let now: @Sendable () -> Date
    private(set) var token: String?
    private(set) var permission: PushPermission = .notDetermined
    private var isSignedIn = false
    /// The report the server last accepted, and when.
    private var lastSent: (report: DeviceReport, at: Date)?
    private var inFlight: Task<Void, Never>?

    private static let logger = Logger(subsystem: "com.slotremind.app", category: "push")

    /// - Parameters:
    ///   - installID: the id the session vault keeps for this install (docs/app-ios.md §2).
    ///   - describeDevice: the version, OS and zone of the moment a report is sent.
    ///   - now: the clock; tests pin it.
    init(
        client: Client, installID: String, environment: PushEnvironment = .current,
        describeDevice: @escaping @Sendable () -> DeviceDescription = { DeviceDescription.current() },
        now: @escaping @Sendable () -> Date = { Date() }
    ) {
        self.client = client
        self.installID = installID
        self.environment = environment
        self.describeDevice = describeDevice
        self.now = now
    }

    /// The report as it would go out now.
    var report: DeviceReport {
        let device = describeDevice()
        return DeviceReport(
            token: token, environment: environment, permission: permission, appVersion: device.appVersion,
            osVersion: device.osVersion, timeZoneIdentifier: device.timeZoneIdentifier)
    }

    // MARK: - When a report is sent

    /// A session was created or restored: the server is told about this install whatever it was told before.
    func sessionStarted() async {
        isSignedIn = true
        lastSent = nil
        await send(reason: "login")
    }

    /// Signed out: nothing is sent until the next session. (`unregister` goes out before the logout itself.)
    func sessionEnded() {
        isSignedIn = false
        lastSent = nil
    }

    /// `scenePhase == .active` with a session in use.
    func foregrounded() async {
        guard isSignedIn else { return }
        await send(reason: "foreground")
    }

    /// APNs gave the app delegate a token.
    func tokenReceived(_ data: Data) async {
        let hex = Self.hex(data)
        guard hex != token else { return }
        token = hex
        Self.logger.notice("push token received …\(DeviceReport.tail(of: hex), privacy: .public)")
        guard isSignedIn else { return }
        await send(reason: "token")
    }

    /// APNs would not give one (no network, the simulator): the token from before, if any, stays.
    func tokenFailed(_ error: any Error) async {
        Self.logger.notice("push token failed: \(String(describing: error), privacy: .public)")
        guard isSignedIn else { return }
        await send(reason: "tokenFailed")
    }

    /// The permission was read, or the user answered the request.
    func permissionChanged(_ permission: PushPermission) async {
        guard permission != self.permission else { return }
        self.permission = permission
        guard isSignedIn else { return }
        await send(reason: "permission")
    }

    /// `unregisterDevice` for this install with the session in use; the failure, when it failed. Whatever the
    /// answer, the next session registers again.
    func unregister() async -> APIFailure? {
        isSignedIn = false
        lastSent = nil
        return await Self.unregister(installID: installID, client: client)
    }

    /// `unregisterDevice` with any client — the one that still speaks with a session being replaced, when another
    /// account signs in (docs/app-ios.md §5.1).
    nonisolated static func unregister(installID: String, client: Client) async -> APIFailure? {
        do {
            switch try await client.unregisterDevice(.init(path: .init(installId: installID))) {
            case .noContent:
                logger.notice("device unregistered")
                return nil
            case .unauthorized:
                return .unauthorized  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                logger.notice("device unregister refused: \(status, privacy: .public)")
                return APIFailure.unexpected(status: status)
            }
        } catch {
            let failure = APIFailure(thrown: error)
            logger.notice("device unregister failed: \(String(describing: failure), privacy: .public)")
            return failure
        }
    }

    // MARK: - Sending

    /// One report after another, never two at once: the second waits, then sees what the first sent.
    private func send(reason: String) async {
        let previous = inFlight
        let task = Task { [weak self] in
            await previous?.value
            await self?.perform(reason: reason)
        }
        inFlight = task
        await task.value
        if inFlight == task {
            inFlight = nil
        }
    }

    private func perform(reason: String) async {
        guard isSignedIn else { return }
        let report = report
        if let lastSent, lastSent.report == report, now().timeIntervalSince(lastSent.at) < Self.repeatInterval {
            return
        }
        do {
            let input = Operations.registerDevice.Input(
                path: .init(installId: installID), body: .json(report.input))
            switch try await client.registerDevice(input) {
            case .ok:
                lastSent = (report, now())
                Self.logger.notice(
                    "device registered reason=\(reason, privacy: .public) token=…\(report.tokenTail, privacy: .public) enabled=\(report.permission.isGranted, privacy: .public)"
                )
            case .badRequest(let badRequest):
                let failure = APIFailure(try badRequest.body.json)
                Self.logger.error("device registration refused: \(String(describing: failure), privacy: .public)")
            case .unauthorized:
                break  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                Self.logger.notice("device registration answered \(status, privacy: .public)")
            }
        } catch {
            let failure = APIFailure(thrown: error)
            Self.logger.notice("device registration failed: \(String(describing: failure), privacy: .public)")
        }
    }

    /// The APNs token as the server expects it: lowercase hex.
    nonisolated static func hex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }
}
