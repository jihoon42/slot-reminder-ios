import UIKit
import UserNotifications

/// UIKit's doors into the app (docs/app-ios.md §2): the APNs token and the notifications themselves, each handed
/// to `PushCoordinator`. What arrives before `SlotRemindApp` has attached one — a tap that started the app is
/// delivered right after launch — is kept until it does.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    var push: PushCoordinator? {
        didSet { replay() }
    }

    private var pendingToken: Result<Data, any Error>?
    private var pendingOpened: [PushNotice] = []

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Set before launching finishes, or the notification that started the app is not delivered.
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    // MARK: - The token

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        if let push {
            push.tokenReceived(deviceToken)
        } else {
            pendingToken = .success(deviceToken)
        }
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: any Error) {
        if let push {
            push.tokenFailed(error)
        } else {
            pendingToken = .failure(error)
        }
    }

    // MARK: - The notifications

    /// In the foreground the notification is shown as it would be in the background — banner, list, sound — and
    /// the screens refresh (§5.3).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        let notice = PushNotice(userInfo: notification.request.content.userInfo)
        await MainActor.run {
            push?.received(notice)
        }
        return [.banner, .list, .sound]
    }

    /// The user tapped the notification: its route goes to the coordinator.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else { return }
        let notice = PushNotice(userInfo: response.notification.request.content.userInfo)
        await MainActor.run {
            opened(notice)
        }
    }

    private func opened(_ notice: PushNotice) {
        if let push {
            push.opened(notice)
        } else {
            pendingOpened.append(notice)
        }
    }

    /// The coordinator is attached: what came before goes to it, in order.
    private func replay() {
        guard let push else { return }
        switch pendingToken {
        case .success(let data): push.tokenReceived(data)
        case .failure(let error): push.tokenFailed(error)
        case nil: break
        }
        pendingToken = nil
        for notice in pendingOpened {
            push.opened(notice)
        }
        pendingOpened = []
    }
}
