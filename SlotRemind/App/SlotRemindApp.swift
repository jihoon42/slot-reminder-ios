import SwiftUI

@main
struct SlotRemindApp: App {
    /// nil only when `API_BASE_URL` is missing or invalid — a build misconfiguration, shown as such.
    private let session: SessionStore?

    init() {
        session = try? AppDependencies.makeSessionStore()
    }

    var body: some Scene {
        WindowGroup {
            if let session {
                RootView()
                    .environment(session)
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
