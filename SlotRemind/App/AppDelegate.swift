import UIKit
import UserNotifications

/// UIKit's doors into the app (docs/app-ios.md §2): the APNs token and the notifications themselves, each handed
/// to `PushCoordinator`. What arrives before `SlotRemindApp` has attached one — a tap that started the app is
/// delivered right after launch — is kept until it does.
///
/// Everything here runs on the main actor, and the notification callbacks are the completion-handler forms, run
/// to the end on the thread the system calls them on — the main one; the `@preconcurrency` conformance checks
/// that at run time (§5.3). The `async` forms are not an option: Swift 6 does not let a main-actor method satisfy
/// them (`UNNotification` is not Sendable), and a `nonisolated` one ends on the cooperative pool, where the system
/// then runs the completion handler — UIKit asserts, and 1.0.0 (1) died that way when a tap on a notification woke
/// the app from the background. `scripts/check-isolation.sh` (`make lint`) keeps `nonisolated` out of this file.
@MainActor
final class AppDelegate: NSObject, UIApplicationDelegate, @preconcurrency UNUserNotificationCenterDelegate {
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
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        push?.received(PushNotice(userInfo: notification.request.content.userInfo))
        completionHandler([.banner, .list, .sound])
    }

    /// The user tapped the notification: its route goes to the coordinator.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }
        guard response.actionIdentifier != UNNotificationDismissActionIdentifier else { return }
        opened(PushNotice(userInfo: response.notification.request.content.userInfo))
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
