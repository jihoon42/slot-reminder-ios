import Foundation
import UserNotifications
import os

/// Whether this app may show notifications on this device (docs/app-ios.md §5.3), as the server is told in
/// `push_enabled` and as the Settings tab shows it. Provisional and ephemeral permission count as granted: the
/// notifications are delivered, quietly.
enum PushPermission: Equatable, Sendable, CaseIterable {
    /// The user has not been asked yet.
    case notDetermined
    case denied
    case authorized

    var isGranted: Bool { self == .authorized }

    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .authorized, .provisional, .ephemeral: self = .authorized
        case .denied: self = .denied
        case .notDetermined: self = .notDetermined
        @unknown default: self = .notDetermined
        }
    }
}

/// The notification permission as the app reads and asks for it; `UNUserNotificationCenter` in the app, a fake
/// under `-uiTesting` and in tests, so that no system dialog comes up there.
protocol NotificationPermissions: Sendable {
    func status() async -> PushPermission
    /// Asks for alerts and sounds (§5.3) and answers with what the user decided; asking again once the user has
    /// decided does nothing, as the system does nothing.
    func request() async -> PushPermission
}

struct SystemNotificationPermissions: NotificationPermissions {
    func status() async -> PushPermission {
        PushPermission(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }

    func request() async -> PushPermission {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return await status()
    }
}

#if DEBUG
    /// Undetermined until asked, then whatever it was told to grant.
    final class FakeNotificationPermissions: NotificationPermissions {
        private let state: OSAllocatedUnfairLock<PushPermission>
        private let grants: Bool

        init(_ initial: PushPermission = .notDetermined, grants: Bool = true) {
            state = OSAllocatedUnfairLock(initialState: initial)
            self.grants = grants
        }

        func status() async -> PushPermission {
            state.withLock { $0 }
        }

        func request() async -> PushPermission {
            state.withLock { status in
                if status == .notDetermined {
                    status = grants ? .authorized : .denied
                }
                return status
            }
        }
    }
#endif
