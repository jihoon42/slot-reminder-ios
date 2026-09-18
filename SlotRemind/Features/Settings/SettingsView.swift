import SwiftUI

/// Notification, account and feed settings (docs/app-ios.md §4). Step 2 shows the account (who is logged
/// in, log out) and the "About" section, which doubles as a check that Config/*.xcconfig reached Info.plist.
struct SettingsView: View {
    @Environment(SessionStore.self) private var session

    var body: some View {
        NavigationStack {
            Form {
                if let user = session.state.user {
                    accountSection(user)
                }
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

    private func accountSection(_ user: User) -> some View {
        Section {
            LabeledContent {
                Text(verbatim: user.login)
            } label: {
                Text("Login", comment: "Settings row: 42 login")
            }
            if let name = user.displayName {
                LabeledContent {
                    Text(verbatim: name)
                } label: {
                    Text("Name", comment: "Settings row: display name from 42")
                }
            }
            if let campusID = user.campusID {
                LabeledContent {
                    Text(campusID, format: .number.grouping(.never))
                } label: {
                    Text("Campus", comment: "Settings row: 42 campus id (the API carries no campus name)")
                }
            }
            LabeledContent {
                Text(verbatim: user.timeZoneIdentifier)
            } label: {
                Text("Time zone", comment: "Settings row: the time zone the server schedules with")
            }
            Button {
                Task { await session.logOut() }
            } label: {
                Text("Log out", comment: "Settings button: revoke the session")
            }
        } header: {
            Text("Account", comment: "Settings section: who is logged in")
        } footer: {
            if user.isDemo {
                Text(
                    "Demo account for App Store review. Nothing here is synced with 42.",
                    comment: "Settings footer shown for the demo user"
                )
            }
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

#if DEBUG
    #Preview {
        SettingsView()
            .environment(AppDependencies.makeUITestingSessionStore())
    }
#endif
