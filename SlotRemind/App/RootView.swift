import SwiftUI

/// Login in front of the app (docs/app-ios.md §5.1): the tabs show only for a signed-in session.
/// Launch and every return to the foreground refresh the session; `slotreminder://auth` links finish a login.
struct RootView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if case .signedIn = session.state {
                MainTabView()
            } else {
                LoginView()
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active else { return }
            Task { await session.refresh() }
        }
        .onOpenURL { url in
            Task { await session.completeLogin(callback: url) }
        }
    }
}

#if DEBUG
    #Preview {
        RootView()
            .environment(AppDependencies.makeUITestingSessionStore())
    }
#endif
