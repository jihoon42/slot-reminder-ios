import Foundation
import ObjectiveC
import Testing
import UserNotifications

@testable import SlotRemind

/// The app delegate's two notification callbacks (docs/app-ios.md §5.3), called the way the system calls them:
/// through their Objective-C completion-handler entry points, on the main thread. UIKit runs the completion
/// handler's work on the thread it is called from and asserts when that is not the main one — 1.0.0 (1) had the
/// `async` forms, `nonisolated`, whose handlers the system ran on the cooperative pool, and died when a tap woke
/// the app from the background. So: each completion handler is run on the main thread, and what the callbacks do
/// is unchanged.
@MainActor
@Suite("AppDelegate · notifications")
struct AppDelegateTests {
    /// `scripts/push-samples/eval_reminder.apns`, as `userInfo` carries it.
    static let reminder: [String: Any] = ["kind": "eval_reminder", "notification_id": 9000, "evaluation_id": 7201]

    @Test("a tapped notification: the completion handler runs on the main thread and the route reaches the coordinator")
    func tapCompletesOnTheMainThread() async throws {
        let harness = try PushCoordinatorTests.Harness(responses: [])
        let delegate = AppDelegate()
        delegate.push = harness.coordinator
        let response = try #require(Self.response(userInfo: Self.reminder))

        let completedOnMain = await Self.tapped(delegate, with: response)
        #expect(completedOnMain)
        #expect(harness.coordinator.takePendingRoute(for: .week) == .evaluation(id: 7201))
        #expect(harness.coordinator.weekTabRequests == 1)
    }

    @Test("a dismissed notification completes on the main thread too, and routes nowhere")
    func dismissCompletesOnTheMainThread() async throws {
        let harness = try PushCoordinatorTests.Harness(responses: [])
        let delegate = AppDelegate()
        delegate.push = harness.coordinator
        let response = try #require(
            Self.response(userInfo: Self.reminder, action: UNNotificationDismissActionIdentifier))

        let completedOnMain = await Self.tapped(delegate, with: response)
        #expect(completedOnMain)
        #expect(harness.coordinator.takePendingRoute(for: .week) == nil)
        #expect(harness.coordinator.weekTabRequests == 0)
    }

    @Test("a notification in the foreground: banner, list and sound on the main thread; the coordinator counts it")
    func presentationIsDecidedOnTheMainThread() async throws {
        let harness = try PushCoordinatorTests.Harness(responses: [])
        let delegate = AppDelegate()
        delegate.push = harness.coordinator
        let notification = try #require(Self.notification(userInfo: Self.reminder))

        let (completedOnMain, options) = await withCheckedContinuation {
            (continuation: CheckedContinuation<(Bool, UNNotificationPresentationOptions), Never>) in
            (delegate as any UNUserNotificationCenterDelegate).userNotificationCenter?(
                .current(), willPresent: notification,
                withCompletionHandler: { options in continuation.resume(returning: (Thread.isMainThread, options)) })
        }
        #expect(completedOnMain)
        #expect(options == [.banner, .list, .sound])
        #expect(harness.coordinator.foregroundNotice?.notice.kind == .evaluationReminder)
        #expect(harness.coordinator.foregroundNotice?.serial == 1)
    }

    @Test("a tap before the coordinator is attached waits for it")
    func tapBeforeTheCoordinatorIsKept() async throws {
        let harness = try PushCoordinatorTests.Harness(responses: [])
        let delegate = AppDelegate()
        let response = try #require(Self.response(userInfo: Self.reminder))

        #expect(await Self.tapped(delegate, with: response))
        #expect(harness.coordinator.weekTabRequests == 0)
        delegate.push = harness.coordinator
        #expect(harness.coordinator.takePendingRoute(for: .week) == .evaluation(id: 7201))
        #expect(harness.coordinator.weekTabRequests == 1)
    }

    /// The tap as the system delivers it — the Objective-C entry point, from the main thread — and whether its
    /// completion handler was run on the main thread. An `async` implementation would answer later, from a
    /// cooperative thread.
    private static func tapped(_ delegate: AppDelegate, with response: UNNotificationResponse) async -> Bool {
        await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            (delegate as any UNUserNotificationCenterDelegate).userNotificationCenter?(
                .current(), didReceive: response,
                withCompletionHandler: { continuation.resume(returning: Thread.isMainThread) })
        }
    }

    // MARK: - The system's objects

    /// `UNNotification` and `UNNotificationResponse` have no public initialisers. The instances are made as the
    /// framework decodes them — allocated, then given their fields through key-value coding — and only when the
    /// fields are where this expects them; nil fails the test that asked, which says the SDK moved them.
    static func notification(userInfo: [String: Any]) -> UNNotification? {
        let content = UNMutableNotificationContent()
        content.userInfo = userInfo
        let request = UNNotificationRequest(identifier: "AppDelegateTests", content: content, trigger: nil)
        return instance(of: UNNotification.self, fields: ["request": request, "date": Date()])
    }

    static func response(
        userInfo: [String: Any], action: String = UNNotificationDefaultActionIdentifier
    ) -> UNNotificationResponse? {
        guard let notification = notification(userInfo: userInfo) else { return nil }
        return instance(
            of: UNNotificationResponse.self, fields: ["notification": notification, "actionIdentifier": action])
    }

    private static func instance<T: NSObject>(of type: T.Type, fields: [String: Any]) -> T? {
        guard fields.keys.allSatisfy({ class_getInstanceVariable(type, "_\($0)") != nil }),
            let object = class_createInstance(type, 0) as? T
        else { return nil }
        for (key, value) in fields {
            object.setValue(value, forKey: key)
        }
        return object
    }
}
