import SwiftUI
import UIKit

/// The top of the Settings tab's notification section (docs/app-ios.md §4, §5.3): whether this iPhone shows the
/// app's notifications. Allowed: a line. Off: the line and a button to the system's notification settings, where
/// it is turned back on. Not decided: the button that asks, as the one-time sheet did. Nothing while the
/// permission has not been read.
struct PushPermissionRows: View {
    let permission: PushPermission?
    var onTurnOn: () -> Void = {}

    @Environment(\.openURL) private var openURL

    var body: some View {
        switch permission {
        case .authorized:
            LabeledContent {
                Text("Allowed", comment: "Settings, notification permission: this iPhone shows the app's notifications")
            } label: {
                Text("On this iPhone", comment: "Settings row: the notification permission on this device")
            }
            .accessibilityIdentifier("settings.pushPermission")
        case .denied:
            LabeledContent {
                Text("Off", comment: "Settings: a reminder or feature that is turned off")
            } label: {
                Text("On this iPhone", comment: "Settings row: the notification permission on this device")
            }
            .accessibilityIdentifier("settings.pushPermission")
            Button(action: openSystemSettings) {
                Text(
                    "Turn on in Settings",
                    comment: "Settings button: open the iPhone's notification settings for the app")
            }
            .accessibilityIdentifier("settings.pushOpenSettings")
        case .notDetermined:
            Button(action: onTurnOn) {
                Text("Turn on notifications", comment: "Permission sheet and Settings button: ask the system")
            }
            .accessibilityIdentifier("settings.pushTurnOn")
        case nil:
            EmptyView()
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
            openURL(url)
        }
    }
}
