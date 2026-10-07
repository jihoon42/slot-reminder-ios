import SwiftUI

/// Moving the server to the device's zone (docs/app-ios.md §2, §4): the confirmation the Week tab's banner and the
/// Settings tab's time zone section both ask, and the one path both take — `updateMe`, then every loaded week again
/// from the server. When `updateMe` fails nothing is touched and the failure is returned for the caller's line.
enum TimeZoneSwitch {
    @MainActor
    static func perform(to identifier: String, session: SessionStore, agenda: AgendaStore) async -> APIFailure? {
        switch await session.updateTimeZone(to: identifier) {
        case .success(let user):
            await agenda.reloadAfterServerZoneChange(user: user)
            return nil
        case .failure(let failure):
            return failure
        }
    }
}

extension View {
    /// "Switch to {device}?": what changing the server's zone moves, and the button that does it.
    func timeZoneSwitchDialog(isPresented: Binding<Bool>, device: String, onSwitch: @escaping () -> Void) -> some View {
        confirmationDialog(
            Text("Switch to \(device)?", comment: "Time zone dialog title: the device's time zone (IANA name)"),
            isPresented: isPresented, titleVisibility: .visible
        ) {
            Button(action: onSwitch) {
                Text("Switch", comment: "Time zone dialog: confirm the change")
            }
        } message: {
            Text(
                "Your weekly classes, quiet hours and daily summary will follow \(device) time.",
                comment: "Time zone dialog message: what changing the server's time zone moves (IANA name)")
        }
    }
}
