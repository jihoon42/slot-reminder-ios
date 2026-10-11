#if DEBUG
    import SwiftUI

    /// The Settings tab in the states of docs/design.md §6, each light and dark: loaded, loading, failed to load, a
    /// save refused, a save lost offline, another time zone on the server, the notification permission in its three
    /// states, the demo account, and the reminder picker. The user is the sample student; "now" is fixed.
    private enum SettingsSample {
        static let user = User(SampleAgenda.student(timeZoneIdentifier: TimeZone.current.identifier))
        /// The server schedules in Paris: the time zone section offers the switch, the digest and quiet hours
        /// carry the note.
        static let parisUser = User(SampleAgenda.student(timeZoneIdentifier: "Europe/Paris"))
        /// The reviewer's account: the footer says what a deletion does, and the button is there (§12-10).
        static let demoUser = User(SampleAgenda.user(timeZone: .current))

        static var settings: NotificationSettings {
            var settings = NotificationSettings.defaults
            settings.evaluationLeads = [1440, 90, 60, 15]
            settings.dailyDigestMinute = 480
            settings.quietHours = .standard
            return settings
        }
    }

    private struct SettingsPreview: View {
        var settings: NotificationSettings? = SettingsSample.settings
        var loadState = SettingsStore.LoadState.loaded
        var saveFailure: SettingsStore.SaveFailure?
        var user = SettingsSample.user
        var pushPermission: PushPermission? = .authorized
        var zoneSwitch = SettingsProgress()
        var deletion = SettingsProgress()

        var body: some View {
            NavigationStack {
                SettingsContent(
                    user: user, settings: settings, loadState: loadState, saveFailure: saveFailure,
                    deviceZoneIdentifier: TimeZone.current.identifier, pushPermission: pushPermission,
                    zoneSwitch: zoneSwitch, deletion: deletion
                )
                .navigationTitle(Text("Settings", comment: "Tab title: notification and account settings"))
            }
        }
    }

    #Preview("Settings · loaded") {
        SettingsPreview()
    }

    #Preview("Settings · loaded · dark") {
        SettingsPreview().preferredColorScheme(.dark)
    }

    #Preview("Settings · loading") {
        SettingsPreview(settings: nil, loadState: .loading)
    }

    #Preview("Settings · loading · dark") {
        SettingsPreview(settings: nil, loadState: .loading).preferredColorScheme(.dark)
    }

    #Preview("Settings · could not load") {
        SettingsPreview(settings: nil, loadState: .failed(.network))
    }

    #Preview("Settings · save refused") {
        SettingsPreview(saveFailure: .init(failure: .validation(["quiet_hours": "x"]), sections: [.quietHours]))
    }

    #Preview("Settings · save refused · dark") {
        SettingsPreview(saveFailure: .init(failure: .validation(["quiet_hours": "x"]), sections: [.quietHours]))
            .preferredColorScheme(.dark)
    }

    #Preview("Settings · offline") {
        SettingsPreview(saveFailure: .init(failure: .network, sections: [.kinds]))
    }

    #Preview("Settings · offline · dark") {
        SettingsPreview(saveFailure: .init(failure: .network, sections: [.kinds])).preferredColorScheme(.dark)
    }

    #Preview("Settings · server in another zone") {
        SettingsPreview(user: SettingsSample.parisUser)
    }

    #Preview("Settings · zone switch failed") {
        SettingsPreview(
            user: SettingsSample.parisUser,
            zoneSwitch: SettingsProgress(message: WeekStatusText.timeZoneFailure(.network)))
    }

    #Preview("Settings · deletion failed") {
        SettingsPreview(deletion: SettingsProgress(message: APIFailure.network.message))
    }

    #Preview("Settings · demo account") {
        SettingsPreview(user: SettingsSample.demoUser)
    }

    #Preview("Settings · notifications allowed") {
        SettingsPreview(pushPermission: .authorized)
    }

    #Preview("Settings · notifications off on the iPhone") {
        SettingsPreview(pushPermission: .denied)
    }

    #Preview("Settings · notifications off on the iPhone · dark") {
        SettingsPreview(pushPermission: .denied).preferredColorScheme(.dark)
    }

    #Preview("Settings · notifications not asked yet") {
        SettingsPreview(pushPermission: .notDetermined)
    }

    #Preview("Reminders · picker") {
        NavigationStack {
            LeadsPicker(title: Text(verbatim: "Evaluation reminders"), leads: SettingsSample.settings.evaluationLeads)
        }
    }

    #Preview("Reminders · picker · dark") {
        NavigationStack {
            LeadsPicker(title: Text(verbatim: "Evaluation reminders"), leads: SettingsSample.settings.evaluationLeads)
        }
        .preferredColorScheme(.dark)
    }
#endif
