import SwiftUI

/// Notification, account and feed settings (docs/app-ios.md §4). Step 1 only shows the "About" section,
/// which doubles as a check that Config/*.xcconfig reached Info.plist.
struct SettingsView: View {
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent {
                        Text(
                            "\(AppConfiguration.version) (\(AppConfiguration.build))",
                            comment: "App version followed by the build number in parentheses"
                        )
                    } label: {
                        Text("Version", comment: "Settings row: app version")
                    }
                    LabeledContent {
                        Text(verbatim: serverDescription)
                            .textSelection(.enabled)
                    } label: {
                        Text("Server", comment: "Settings row: API server address")
                    }
                } header: {
                    Text("About", comment: "Settings section: version and server")
                }
            }
            .navigationTitle(Text("Settings", comment: "Tab title: notification and account settings"))
        }
    }

    private var serverDescription: String {
        do {
            return try AppConfiguration.apiBaseURL.absoluteString
        } catch {
            return String(localized: "Not configured", comment: "Shown when API_BASE_URL is missing or invalid")
        }
    }
}

#Preview {
    SettingsView()
}
