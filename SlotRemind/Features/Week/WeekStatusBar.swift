import SwiftUI

/// What the banner's button is doing, and how the last try ended.
struct WeekBannerProgress: Equatable, Sendable {
    /// Signing in or changing the zone is under way: the buttons wait.
    var isBusy = false
    /// One line in the banner: why signing in or changing the zone did not work.
    var message: String?
}

/// The Week tab between its toolbar and the grid (docs/app-ios.md §4), drawn from a `WeekStatus`: the status line,
/// which keeps its height whatever it says, and under it at most one banner. System pieces only (design.md §1, §2).
/// Unlike the grid, these follow Dynamic Type.
struct WeekStatusBar: View {
    let status: WeekStatus
    /// The current time, from the caller's `TimelineView`: "2 minutes ago" is counted from it.
    let now: Date
    var progress = WeekBannerProgress()
    var onSignIn: () -> Void = {}
    /// Called once the user has confirmed the change in the dialog.
    var onSwitchTimeZone: (TimeZoneMismatch) -> Void = { _ in }
    var onKeepTimeZone: (TimeZoneMismatch) -> Void = { _ in }

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(spacing: 0) {
            line
            switch status.banner {
            case .paused:
                PausedBanner(progress: progress, onSignIn: onSignIn)
            case .timeZone(let mismatch):
                TimeZoneBanner(
                    mismatch: mismatch, progress: progress, onSwitch: { onSwitchTimeZone(mismatch) },
                    onKeep: { onKeepTimeZone(mismatch) })
            case nil:
                EmptyView()
            }
        }
    }

    private var line: some View {
        HStack(spacing: 4) {
            if case .offline = status.line {
                Image(systemName: "wifi.slash")
            }
            // A blank line still holds a space: the line is as tall as its text at any text size.
            Text(verbatim: WeekStatusText.text(for: status.line, now: now, locale: locale) ?? " ")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 16)
        .padding(.bottom, 4)
        .accessibilityElement(children: .combine)
        .accessibilityHidden(status.line == .blank)
        .accessibilityIdentifier("week.status")
    }
}

/// "Your 42 login expired": the server paused the sync until the user signs in to 42 again.
private struct PausedBanner: View {
    let progress: WeekBannerProgress
    let onSignIn: () -> Void

    var body: some View {
        WeekBannerLayout(symbol: "pause.circle", failure: progress.message) {
            Text(
                "Your 42 login expired. Sign in again to keep syncing.",
                comment: "Week banner: the server paused the 42 sync because the 42 login is no longer valid")
        } actions: {
            Button(action: onSignIn) {
                Text("Sign in", comment: "Week banner button: go through the 42 login again")
            }
            .buttonStyle(.borderedProminent)
            if progress.isBusy {
                ProgressView()
            }
        }
        .disabled(progress.isBusy)
        .accessibilityIdentifier("week.banner.paused")
    }
}

/// "This device is in …, but your timetable and notifications use …": switch the server's zone, after a
/// confirmation, or keep both as they are.
private struct TimeZoneBanner: View {
    let mismatch: TimeZoneMismatch
    let progress: WeekBannerProgress
    let onSwitch: () -> Void
    let onKeep: () -> Void

    @State private var isConfirming = false

    var body: some View {
        let device = mismatch.device.identifier
        WeekBannerLayout(symbol: "globe", failure: progress.message) {
            Text(
                "This device is in \(device), but your timetable and notifications use \(mismatch.server.identifier).",
                comment: "Week banner: the device's time zone, then the one the server schedules in (IANA names)")
        } actions: {
            Button {
                isConfirming = true
            } label: {
                Text("Switch time zone", comment: "Week banner button: make the server use the device's time zone")
            }
            .buttonStyle(.borderedProminent)
            Button(action: onKeep) {
                Text("Keep", comment: "Week banner button: leave both time zones as they are and hide the banner")
            }
            .buttonStyle(.bordered)
            if progress.isBusy {
                ProgressView()
            }
        }
        .disabled(progress.isBusy)
        .accessibilityIdentifier("week.banner.timeZone")
        .confirmationDialog(
            Text("Switch to \(device)?", comment: "Time zone dialog title: the device's time zone (IANA name)"),
            isPresented: $isConfirming, titleVisibility: .visible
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

/// A banner's shape: a symbol, the message, a line for what went wrong, the buttons — on the system's secondary
/// background, edge to edge.
private struct WeekBannerLayout<Message: View, Actions: View>: View {
    let symbol: String
    let failure: String?
    @ViewBuilder let message: Message
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 8) {
                message
                if let failure {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(Token.conflictBadge)
                        Text(verbatim: failure)
                    }
                }
                HStack(spacing: 8) {
                    actions
                }
                .controlSize(.small)
            }
        }
        .font(.footnote)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(Color(uiColor: .secondarySystemBackground))
    }
}
