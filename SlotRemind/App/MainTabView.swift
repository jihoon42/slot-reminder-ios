import SwiftUI

/// The four tabs of docs/app-ios.md §4: Week · Upcoming · Timetable · Settings. Icons: design.md §4.4. A tapped
/// notification brings the Week tab to the front, where its route is taken (§5.3), and the one-time offer to turn
/// notifications on is made over the tabs once the first agenda is in.
struct MainTabView: View {
    enum Tab: Hashable {
        case week
        case upcoming
        case timetable
        case settings
    }

    @Environment(AgendaStore.self) private var agenda
    @Environment(PushCoordinator.self) private var push

    @State private var tab = Tab.week

    var body: some View {
        @Bindable var push = push
        TabView(selection: $tab) {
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
        .onChange(of: push.weekTabRequests) {
            tab = .week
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
