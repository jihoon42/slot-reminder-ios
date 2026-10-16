import SwiftUI

/// The five tabs of docs/app-ios.md §4: Home · Week · Upcoming · Timetable · Settings. Icons: design.md §4.4. A
/// tapped notification brings the tab its route is for to the front — the Home tab for an exam, the Week tab for
/// the rest — where the route is taken (§5.3), and the one-time offer to turn notifications on is made over the
/// tabs once the first agenda is in.
struct MainTabView: View {
    enum Tab: Hashable {
        case home
        case week
        case upcoming
        case timetable
        case settings
    }

    @Environment(AgendaStore.self) private var agenda
    @Environment(PushCoordinator.self) private var push

    @State private var tab = Tab.home

    var body: some View {
        @Bindable var push = push
        TabView(selection: $tab) {
            HomeView()
                .tabItem {
                    Label {
                        Text(
                            "Home", comment: "Tab title: this month's logtime and the exams the user is registered for")
                    } icon: {
                        Image(systemName: "house")
                    }
                }
                .tag(Tab.home)
            WeekView()
                .tabItem {
                    Label {
                        Text("Week", comment: "Tab title: the weekly grid")
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }
                .tag(Tab.week)
            UpcomingView()
                .tabItem {
                    Label {
                        Text("Upcoming", comment: "Tab title: the next 14 days as a list")
                    } icon: {
                        Image(systemName: "list.bullet")
                    }
                }
                .tag(Tab.upcoming)
            TimetableListView()
                .tabItem {
                    Label {
                        Text("Timetable", comment: "Tab title: weekly class timetables")
                    } icon: {
                        Image(systemName: "tablecells")
                    }
                }
                .tag(Tab.timetable)
            SettingsView()
                .tabItem {
                    Label {
                        Text("Settings", comment: "Tab title: notification and account settings")
                    } icon: {
                        Image(systemName: "gearshape")
                    }
                }
                .tag(Tab.settings)
        }
        // A tap brings the tab its route is for to the front — at the first appearance too, when the tap started
        // the app and the route waits already; a route taken by then (another account's tabs) moves nothing.
        .onChange(of: push.weekTabRequests, initial: true) {
            if push.pendingRoute?.destination == .week {
                tab = .week
            }
        }
        .onChange(of: push.homeTabRequests, initial: true) {
            if push.pendingRoute?.destination == .home {
                tab = .home
            }
        }
        // The first agenda is on screen: the moment for the one offer to turn notifications on (§5.3).
        .onChange(of: agendaReady, initial: true) { _, isReady in
            push.agendaReadyChanged(isReady)
        }
        .sheet(isPresented: $push.isOfferingPermission) {
            PushPermissionSheet(
                onTurnOn: { Task { await push.requestPermission() } }, onNotNow: { push.declinePermission() })
        }
    }

    /// The first agenda load is over: something is on hand, or the attempt ended (offline: the status line says).
    private var agendaReady: Bool {
        agenda.isFirstLoadOver
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting()
        MainTabView()
            .environment(stores: stores)
    }
#endif
