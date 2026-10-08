import SwiftUI

/// The one-time offer to turn notifications on (docs/app-ios.md §5.3; the one paragraph design.md §2 allows before
/// a permission request): what the notifications are about, in three lines, and two buttons. "Turn on
/// notifications" asks the system; "Not now" leaves the Settings tab to offer it again. Shown over the tabs once
/// the first agenda is on screen, never twice.
struct PushPermissionSheet: View {
    var onTurnOn: () -> Void = {}
    var onNotNow: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("Notifications", comment: "Permission sheet title: what the notifications are about")
                .font(.title2.weight(.semibold))
            VStack(alignment: .leading, spacing: 16) {
                line(symbol: AgendaItem.Kind.evaluation.symbolName) {
                    Text(
                        "Reminders before your evaluations",
                        comment: "Permission sheet, first line: what evaluation reminders are")
                }
                line(symbol: "calendar.badge.plus") {
                    Text(
                        "New bookings and cancellations",
                        comment: "Permission sheet, second line: notices when an evaluation is booked or cancelled")
                }
                line(symbol: AgendaItem.Kind.slotWindow.symbolName) {
                    Text(
                        "Open slots nobody has booked yet",
                        comment: "Permission sheet, third line: reminders of an open, unbooked slot")
                }
            }
            VStack(spacing: 8) {
                Button(action: onTurnOn) {
                    Text("Turn on notifications", comment: "Permission sheet and Settings button: ask the system")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("push.prompt.turnOn")
                Button(action: onNotNow) {
                    Text("Not now", comment: "Permission sheet: close it without asking the system")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("push.prompt.notNow")
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .presentationDetents([.medium])
    }

    private func line(symbol: String, @ViewBuilder text: () -> Text) -> some View {
        Label {
            text()
        } icon: {
            Image(systemName: symbol)
                .foregroundStyle(Token.accent)
        }
    }
}
