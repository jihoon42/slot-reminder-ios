import SwiftUI

/// Login in front of the app (docs/app-ios.md §5.1): the tabs show only for a signed-in session.
/// Launch and every return to the foreground refresh the session and the agenda (§5.2); a login that completes
/// loads the agenda, a logout forgets it, the timetables and a running event write, and another account taking
/// the session over is both —
/// with the tabs started over for the new user; `slotreminder://auth` links finish a login.
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AgendaStore.self) private var agenda
    @Environment(TimetableStore.self) private var timetables
    @Environment(EventStore.self) private var events
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if case .signedIn(let user) = session.state {
                // Another account: the week on screen, the scroll position and every tab's state begin again.
                MainTabView()
                    .id(user.id)
            } else {
                LoginView()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task { await session.refresh() }
            // The cached profile is enough to start loading; `refresh()` only confirms it.
            if let user = session.state.user {
                Task { await agenda.refresh(user: user, trigger: .foreground) }
            }
        }
        .onChange(of: session.state.user) { previous, current in
            timetables.sessionUserChanged(from: previous, to: current)
            events.sessionUserChanged(from: previous, to: current)
            Task { await agenda.sessionUserChanged(from: previous, to: current) }
        }
        .onOpenURL { url in
            Task { await session.completeLogin(callback: url) }
        }
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting()
        RootView()
            .environment(stores: stores)
    }
#endif
