import SwiftUI

/// The Settings tab (docs/app-ios.md §4): the notification settings, saved as they are changed (`SettingsStore`),
/// the language the server renders in, the two time zones, the way to the calendar feeds, the account — who is
/// logged in, log out, delete the account (on the shared demo account too: the server puts the sample data back,
/// §12-10) — and the "About" section: the version, the server (a check that Config/*.xcconfig reached Info.plist)
/// and the privacy policy and support pages (`SupportLinks`). A system `Form` throughout (design.md §3).
struct SettingsView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AgendaStore.self) private var agenda
    @Environment(SettingsStore.self) private var settings
    @Environment(PushCoordinator.self) private var push

    @State private var zoneSwitch = SettingsProgress()
    @State private var deletion = SettingsProgress()
    @State private var isConfirmingDeletion = false

    var body: some View {
        NavigationStack {
            SettingsContent(
                user: session.state.user,
                settings: settings.settings,
                loadState: settings.loadState,
                saveFailure: settings.saveFailure,
                deviceZoneIdentifier: TimeZone.current.identifier,
                pushPermission: push.permission,
                zoneSwitch: zoneSwitch,
                deletion: deletion,
                onChange: { section, change in settings.update(section, change) },
                onRetryLoad: { Task { await settings.load() } },
                onTurnOnNotifications: { Task { await push.requestPermission() } },
                onSwitchTimeZone: switchTimeZone,
                onLogOut: { Task { await session.logOut() } },
                onDeleteAccount: { isConfirmingDeletion = true }
            )
            .navigationTitle(Text("Settings", comment: "Tab title: notification and account settings"))
            .confirmationDialog(
                Text("Delete your account?", comment: "Settings: asked before the account is deleted"),
                isPresented: $isConfirmingDeletion, titleVisibility: .visible
            ) {
                Button(role: .destructive, action: deleteAccount) {
                    Text(
                        "Delete account",
                        comment: "Settings: the red button that deletes the account, and its confirmation")
                }
            } message: {
                Text(
                    "Your notification settings, timetables, events, calendar feeds and devices on this server will be deleted. Nothing changes on 42.",
                    comment: "Settings, delete confirmation: what goes with the account")
            }
        }
        .task {
            if settings.loadState == .idle {
                await settings.load()
            }
        }
        // Leaving the tab sends a change that was still waiting for the half second.
        .onDisappear {
            Task { await settings.flush() }
        }
    }

    /// The time zone section's "Switch": the same path as the Week tab's banner (`TimeZoneSwitch`).
    private func switchTimeZone() {
        Task {
            zoneSwitch = SettingsProgress(isBusy: true)
            let failure = await TimeZoneSwitch.perform(
                to: TimeZone.current.identifier, session: session, agenda: agenda)
            zoneSwitch = SettingsProgress(message: failure.map(WeekStatusText.timeZoneFailure))
        }
    }

    /// `deleteMe`, then the login screen; a failure is said under the account section and nothing changes.
    private func deleteAccount() {
        Task {
            deletion = SettingsProgress(isBusy: true)
            let failure = await session.deleteAccount()
            deletion = SettingsProgress(message: failure?.message)
        }
    }
}

/// What a button of the Settings tab is doing, and how its last try ended.
struct SettingsProgress: Equatable, Sendable {
    var isBusy = false
    /// One line under the section: why the last try did not work.
    var message: String?
}

/// The Settings tab under its navigation bar, as values (design.md §6): `SettingsView` fills it from the stores,
/// previews pass each state directly.
struct SettingsContent: View {
    let user: User?
    /// nil until the notification settings are loaded.
    let settings: NotificationSettings?
    let loadState: SettingsStore.LoadState
    var saveFailure: SettingsStore.SaveFailure?
    let deviceZoneIdentifier: String
    /// Whether this iPhone shows the app's notifications (docs/app-ios.md §5.3); nil until read.
    var pushPermission: PushPermission?
    var zoneSwitch = SettingsProgress()
    var deletion = SettingsProgress()
    var onChange: (SettingsStore.Section, (inout NotificationSettings) -> Void) -> Void = { _, _ in }
    var onRetryLoad: () -> Void = {}
    /// "Turn on notifications": the system asks.
    var onTurnOnNotifications: () -> Void = {}
    var onSwitchTimeZone: () -> Void = {}
    var onLogOut: () -> Void = {}
    var onDeleteAccount: () -> Void = {}

    @Environment(\.locale) private var locale

    var body: some View {
        Form {
            if let settings {
                NotificationSettingsSections(
                    settings: settings, saveFailure: saveFailure, serverZoneIdentifier: user?.timeZoneIdentifier,
                    deviceZoneIdentifier: deviceZoneIdentifier, pushPermission: pushPermission, onChange: onChange,
                    onTurnOnNotifications: onTurnOnNotifications)
            } else {
                loadingSection
            }
            if let user {
                languageSection(user)
                timeZoneSection(user)
            }
            Section {
                NavigationLink {
                    FeedsView()
                } label: {
                    Label {
                        Text("Calendar feeds", comment: "Settings row and screen title: the ICS feeds")
                    } icon: {
                        Image(systemName: "calendar.badge.plus")
                    }
                }
                .accessibilityIdentifier("settings.feeds")
            } footer: {
                Text(
                    "Show your evaluations and open slots in the Calendar app.",
                    comment: "Settings footer under the calendar feeds row")
            }
            if let user {
                accountSection(user)
            }
            aboutSection
        }
    }

    /// Where the notification sections go while they are not there: the permission, then a spinner, or what went
    /// wrong and a retry.
    @ViewBuilder private var loadingSection: some View {
        Section {
            PushPermissionRows(permission: pushPermission, onTurnOn: onTurnOnNotifications)
            switch loadState {
            case .idle, .loading, .loaded:
                HStack {
                    Spacer()
                    ProgressView()
                    Spacer()
                }
            case .failed(let failure):
                Label {
                    Text(verbatim: failure.message)
                } icon: {
                    Image(systemName: failure == .network ? "wifi.slash" : "exclamationmark.triangle")
                }
                Button(action: onRetryLoad) {
                    Text("Try again", comment: "Button: repeat a load that failed")
                }
            }
        } header: {
            Text("Notifications", comment: "Settings section: which kinds of notification are sent")
        }
    }

    private func languageSection(_ user: User) -> some View {
        Section {
            LabeledContent {
                Text(verbatim: SettingsText.languageName(user.locale, in: locale))
            } label: {
                Text("Notification language", comment: "Settings row: the language the server writes notifications in")
            }
        } footer: {
            Text(
                "Notifications, the daily summary and calendar feeds are written in this language. It follows your iPhone's language when the server has it (Korean, English, French, Portuguese).",
                comment: "Settings footer under the notification language row")
        }
    }

    private func timeZoneSection(_ user: User) -> some View {
        let differs = user.timeZoneIdentifier != deviceZoneIdentifier
        return Section {
            LabeledContent {
                Text(verbatim: deviceZoneIdentifier)
            } label: {
                Text("This device", comment: "Settings row: the device's time zone (IANA name)")
            }
            LabeledContent {
                Text(verbatim: user.timeZoneIdentifier)
            } label: {
                Text("Server", comment: "Settings row: API server address")
            }
            if differs, !user.isDemo {
                Button(action: onSwitchTimeZone) {
                    HStack {
                        Text(
                            "Switch time zone",
                            comment: "Week banner button: make the server use the device's time zone")
                        if zoneSwitch.isBusy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(zoneSwitch.isBusy)
                .accessibilityIdentifier("settings.switchTimeZone")
            }
        } header: {
            Text("Time zone", comment: "Settings row: the time zone the server schedules with")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if differs {
                    Text(
                        "Your timetable and notifications follow the server's time zone.",
                        comment: "Settings footer when the device's and the server's time zones differ")
                }
                if let message = zoneSwitch.message {
                    IssueLine(message: message)
                }
            }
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
            Button(action: onLogOut) {
                Text("Log out", comment: "Settings button: revoke the session")
            }
            .disabled(deletion.isBusy)
            // On the demo account too (docs/app-ios.md §12-10): the server answers its deletion by putting the
            // sample data back, and reviewers check the deletion path with that account.
            Button(role: .destructive, action: onDeleteAccount) {
                HStack {
                    Text(
                        "Delete account",
                        comment: "Settings: the red button that deletes the account, and its confirmation")
                    if deletion.isBusy {
                        Spacer()
                        ProgressView()
                    }
                }
            }
            .disabled(deletion.isBusy)
            .accessibilityIdentifier("settings.deleteAccount")
        } header: {
            Text("Account", comment: "Settings section: who is logged in")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if user.isDemo {
                    Text(
                        "Demo account for App Store review. Nothing here is synced with 42. Deleting the account puts the sample data back.",
                        comment: "Settings footer shown for the demo user"
                    )
                }
                if let message = deletion.message {
                    IssueLine(message: message)
                }
            }
        }
    }

    private var aboutSection: some View {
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
            // The pages App Store Connect points at as well (docs/release.md §2); they open in the browser.
            Link(destination: SupportLinks.privacyPolicy) {
                Text("Privacy policy", comment: "Settings row: opens the privacy policy page in the browser")
            }
            .accessibilityIdentifier("settings.privacyPolicy")
            Link(destination: SupportLinks.support) {
                Text("Support", comment: "Settings row: opens the support page in the browser")
            }
            .accessibilityIdentifier("settings.support")
        } header: {
            Text("About", comment: "Settings section: version and server")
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

/// The notification settings as form sections (docs/app-ios.md §4): the two reminders' leads, which kinds are
/// sent, the daily summary, the quiet hours. Each change goes back whole through `onChange` with the section it
/// came from; a save that failed is said under that section.
struct NotificationSettingsSections: View {
    let settings: NotificationSettings
    var saveFailure: SettingsStore.SaveFailure?
    /// The zone the digest and the quiet hours are counted in; a note says so when it is not the device's.
    let serverZoneIdentifier: String?
    let deviceZoneIdentifier: String
    /// Whether this iPhone shows the app's notifications: the first rows of the notification section (§5.3).
    var pushPermission: PushPermission?
    var onChange: (SettingsStore.Section, (inout NotificationSettings) -> Void) -> Void = { _, _ in }
    var onTurnOnNotifications: () -> Void = {}

    @Environment(\.locale) private var locale
    /// The quiet hours would start and end at the same minute: the server refuses that, so the picker is not
    /// followed and this says why.
    @State private var quietHoursClash = false

    /// What the digest switch turns on: 08:00.
    static let standardDigestMinute = 480

    var body: some View {
        Section {
            NavigationLink {
                LeadsPicker(
                    title: Text(
                        "Evaluation reminders", comment: "Settings row and picker title: leads before an evaluation"),
                    leads: settings.evaluationLeads
                ) { leads in
                    onChange(.evaluationLeads) { $0.evaluationLeads = leads }
                }
            } label: {
                LabeledContent {
                    Text(verbatim: SettingsText.leadsSummary(settings.evaluationLeads, locale: locale))
                } label: {
                    Text("Evaluation reminders", comment: "Settings row and picker title: leads before an evaluation")
                }
            }
            .accessibilityIdentifier("settings.evaluationLeads")
            NavigationLink {
                LeadsPicker(
                    title: Text(
                        "Open slot reminders",
                        comment: "Settings row and picker title: leads before an open, unbooked slot"),
                    leads: settings.slotLeads
                ) { leads in
                    onChange(.slotLeads) { $0.slotLeads = leads }
                }
            } label: {
                LabeledContent {
                    Text(verbatim: SettingsText.leadsSummary(settings.slotLeads, locale: locale))
                } label: {
                    Text(
                        "Open slot reminders",
                        comment: "Settings row and picker title: leads before an open, unbooked slot")
                }
            }
            .accessibilityIdentifier("settings.slotLeads")
        } header: {
            Text("Reminders", comment: "Settings section: the leads of the evaluation and slot reminders")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    "An open slot reminder means nobody has booked the slot yet.",
                    comment: "Settings footer under the reminder rows")
                Text(
                    "Exam reminders use the evaluation leads.",
                    comment:
                        "Settings footer under the reminder rows: the server reminds of exams with the evaluation leads"
                )
                failureLine(for: [.evaluationLeads, .slotLeads])
            }
        }
        Section {
            PushPermissionRows(permission: pushPermission, onTurnOn: onTurnOnNotifications)
            Toggle(isOn: binding(.kinds, \.notifyEvaluationCreated)) {
                Text("New evaluation booked", comment: "Settings toggle: notify when an evaluation is booked")
            }
            .accessibilityIdentifier("settings.notifyEvaluationCreated")
            Toggle(isOn: binding(.kinds, \.notifyEvaluationCancelled)) {
                Text("Evaluation cancelled", comment: "Settings toggle: notify when an evaluation is cancelled")
            }
            .accessibilityIdentifier("settings.notifyEvaluationCancelled")
            Toggle(isOn: binding(.kinds, \.notifyConflict)) {
                Text(
                    "Conflict with an event",
                    comment: "Settings toggle: notify when an evaluation or slot overlaps a weekly or personal event")
            }
            .accessibilityIdentifier("settings.notifyConflict")
        } header: {
            Text("Notifications", comment: "Settings section: which kinds of notification are sent")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if pushPermission == .denied {
                    Text(
                        "Notifications are off for this app in the iPhone Settings. Reminders still appear in the notification history.",
                        comment: "Settings footer when the notification permission was denied")
                }
                failureLine(for: [.kinds])
            }
        }
        Section {
            Toggle(isOn: digestOn) {
                Text(
                    "Daily summary", comment: "Settings toggle and section: one notification a day with the day's items"
                )
            }
            .accessibilityIdentifier("settings.dailyDigest")
            if settings.dailyDigestMinute != nil {
                LabeledContent {
                    QuarterHourPicker(minute: digestMinute, identifier: "settings.dailyDigestTime")
                } label: {
                    Text("Time", comment: "Settings row: the time of day the daily summary goes out")
                }
            }
        } header: {
            Text("Daily summary", comment: "Settings toggle and section: one notification a day with the day's items")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                zoneNote
                failureLine(for: [.dailyDigest])
            }
        }
        Section {
            Toggle(isOn: quietHoursOn) {
                Text(
                    "Quiet hours",
                    comment: "Settings toggle and section: a span of the day notifications are held back in")
            }
            .accessibilityIdentifier("settings.quietHours")
            if let hours = settings.quietHours {
                LabeledContent {
                    QuarterHourPicker(
                        minute: quietHoursMinute(\.startMinute, hours), identifier: "settings.quietHoursStart")
                } label: {
                    Text("Start", comment: "Settings row: when the quiet hours begin")
                }
                LabeledContent {
                    QuarterHourPicker(
                        minute: quietHoursMinute(\.endMinute, hours), identifier: "settings.quietHoursEnd")
                } label: {
                    Text("End", comment: "Settings row: when the quiet hours end")
                }
            }
        } header: {
            Text(
                "Quiet hours", comment: "Settings toggle and section: a span of the day notifications are held back in")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text(
                    "Quiet hours may run past midnight. Reminders are still sent during them.",
                    comment: "Settings footer under the quiet hours")
                zoneNote
                if quietHoursClash {
                    IssueLine(
                        message: String(
                            localized: "Start and end must differ.",
                            comment: "Settings, under the quiet hours: the two times were set to the same minute"))
                }
                failureLine(for: [.quietHours])
            }
        }
    }

    /// The server counts the digest and the quiet hours in its own zone; said when that is not this device's.
    @ViewBuilder private var zoneNote: some View {
        if let serverZoneIdentifier, serverZoneIdentifier != deviceZoneIdentifier {
            Text(
                "Times follow the server's time zone, \(serverZoneIdentifier).",
                comment: "Settings footer: the digest and quiet hours are counted in the server's zone (IANA name)")
        }
    }

    @ViewBuilder private func failureLine(for sections: Set<SettingsStore.Section>) -> some View {
        if let saveFailure, !saveFailure.sections.isDisjoint(with: sections) {
            IssueLine(message: SettingsText.saveFailureMessage(saveFailure.failure))
        }
    }

    private func binding(
        _ section: SettingsStore.Section, _ keyPath: WritableKeyPath<NotificationSettings, Bool>
    ) -> Binding<Bool> {
        Binding {
            settings[keyPath: keyPath]
        } set: { value in
            onChange(section) { $0[keyPath: keyPath] = value }
        }
    }

    private var digestOn: Binding<Bool> {
        Binding {
            settings.dailyDigestMinute != nil
        } set: { isOn in
            onChange(.dailyDigest) { $0.dailyDigestMinute = isOn ? Self.standardDigestMinute : nil }
        }
    }

    private var digestMinute: Binding<Int> {
        Binding {
            settings.dailyDigestMinute ?? Self.standardDigestMinute
        } set: { minute in
            onChange(.dailyDigest) { $0.dailyDigestMinute = minute }
        }
    }

    private var quietHoursOn: Binding<Bool> {
        Binding {
            settings.quietHours != nil
        } set: { isOn in
            quietHoursClash = false
            onChange(.quietHours) { $0.quietHours = isOn ? .standard : nil }
        }
    }

    /// One of the two quiet hour pickers. A value that would make the start and the end the same is not taken.
    private func quietHoursMinute(_ keyPath: WritableKeyPath<QuietHours, Int>, _ hours: QuietHours) -> Binding<Int> {
        Binding {
            hours[keyPath: keyPath]
        } set: { minute in
            var changed = hours
            changed[keyPath: keyPath] = minute
            guard changed.isValid else {
                quietHoursClash = true
                return
            }
            quietHoursClash = false
            onChange(.quietHours) { $0.quietHours = changed }
        }
    }
}

/// One line that says what went wrong, in a section's footer.
struct IssueLine: View {
    let message: String

    var body: some View {
        Text(verbatim: message)
            .foregroundStyle(.red)
            .accessibilityIdentifier("settings.issue")
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting(options: UITestOptions(startsSignedIn: true))
        SettingsView()
            .environment(stores: stores)
    }
#endif
