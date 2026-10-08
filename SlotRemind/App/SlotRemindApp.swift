import SwiftUI

@main
struct SlotRemindApp: App {
    /// APNs tokens and notifications come in through UIKit's delegate (docs/app-ios.md §2) and go to the push
    /// coordinator.
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    /// nil only when `API_BASE_URL` is missing or invalid or Application Support cannot be used — build or device
    /// misconfigurations, shown as such.
    private let stores: AppDependencies.Stores?

    init() {
        stores = try? AppDependencies.make()
        appDelegate.push = stores?.push
    }

    var body: some Scene {
        WindowGroup {
            if let stores {
                RootView()
                    .environment(stores: stores)
            } else {
                ContentUnavailableView {
                    Label {
                        Text("Not configured", comment: "Shown when API_BASE_URL is missing or invalid")
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                } description: {
                    Text(
                        "API_BASE_URL is missing or invalid in Info.plist.",
                        comment: "Explains the Not configured screen; a build problem, not a user error"
                    )
                }
            }
        }
    }
}
