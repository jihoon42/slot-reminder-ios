import SwiftUI

/// Login in front of the app (docs/app-ios.md §5.1): the tabs show only for a signed-in session.
/// Launch and every return to the foreground refresh the session, bring the server's language in line with the
/// device's (§8), refresh the agenda (§5.2) and tell the server where this install stands for push (§5.3); a login
/// that completes loads the agenda and registers the install, a logout forgets the agenda, the timetables, the
/// settings, the feeds, the history and a running event write, and another account taking the session over is
/// both — with the tabs started over for the new user; a `slotreminder://auth` link finishes a login while this
/// app's own login browser is up (§5.1), and is ignored at any other time; the widget's `slotreminder://week` link
/// goes to the Week tab the way a tapped notification does (§4 "위젯"). Leaving for the background sends a
/// settings change that is still waiting. A notification that arrives in the foreground refreshes the history and,
/// when it is about the agenda, the agenda; one about an exam refreshes the Home tab (1.1), which every return to
/// the foreground refreshes too once it has been read.
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AgendaStore.self) private var agenda
    @Environment(TimetableStore.self) private var timetables
    @Environment(EventStore.self) private var events
    @Environment(SettingsStore.self) private var settings
    @Environment(FeedStore.self) private var feeds
    @Environment(NotificationHistoryStore.self) private var notifications
    @Environment(HomeStore.self) private var home
    @Environment(PushCoordinator.self) private var push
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
            switch phase {
            case .active:
                Task {
                    await session.refresh()
                    await session.syncLocale()
                }
                // The cached profile is enough to start loading; `refresh()` only confirms it.
                if let user = session.state.user {
                    Task { await agenda.refresh(user: user, trigger: .foreground) }
                }
                if session.state.user != nil, home.loadState != .idle {
                    Task { await home.load() }
                }
                push.foregrounded(user: session.state.user)
            case .background:
                Task { await settings.flush() }
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        .onChange(of: session.state.user) { previous, current in
            timetables.sessionUserChanged(from: previous, to: current)
            events.sessionUserChanged(from: previous, to: current)
            settings.sessionUserChanged(from: previous, to: current)
            feeds.sessionUserChanged(from: previous, to: current)
            notifications.sessionUserChanged(from: previous, to: current)
            home.sessionUserChanged(from: previous, to: current)
            push.sessionUserChanged(from: previous, to: current)
            Task { await agenda.sessionUserChanged(from: previous, to: current) }
            // A login, or another account: the server's language follows this device's (§8).
            if let current, previous?.id != current.id {
                Task { await session.syncLocale() }
            }
        }
        // A notification shown while the app is in front: the history has a new row, and the agenda may have
        // changed — read it again, without asking for a 42 sync (the server just ran one to plan the notification).
        .onChange(of: push.foregroundNotice) { _, foregroundNotice in
            guard let foregroundNotice else { return }
            if notifications.loadState == .loaded {
                Task { await notifications.load() }
            }
            if foregroundNotice.notice.concernsAgenda, let user = session.state.user {
                Task { await agenda.refresh(user: user, trigger: .push) }
            }
            if foregroundNotice.notice.concernsExams, home.loadState != .idle {
                Task { await home.load() }
            }
        }
        // The widget's link takes the way of a tapped notification: the Week tab, at the day it names (`AppLink`).
        // A login callback is this app's own round trip only while its login browser is up (§5.1): any other such
        // link carries somebody else's code and would sign this device in to their account.
        .onOpenURL { url in
            if let route = AppLink.route(for: url) {
                push.open(route)
            } else {
                Task { await session.completeLogin(callback: url) }
            }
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
