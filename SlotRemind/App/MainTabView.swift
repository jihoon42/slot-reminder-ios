import SwiftUI

/// The four tabs of docs/app-ios.md §4: Week · Upcoming · Timetable · Settings. Icons: design.md §4.4.
struct MainTabView: View {
    var body: some View {
        TabView {
            WeekView()
                .tabItem {
                    Label {
                        Text("Week", comment: "Tab title: the weekly grid")
                    } icon: {
                        Image(systemName: "calendar")
                    }
                }
            UpcomingView()
                .tabItem {
                    Label {
                        Text("Upcoming", comment: "Tab title: the next 14 days as a list")
                    } icon: {
                        Image(systemName: "list.bullet")
                    }
                }
            TimetableListView()
                .tabItem {
                    Label {
                        Text("Timetable", comment: "Tab title: weekly class timetables")
                    } icon: {
                        Image(systemName: "tablecells")
                    }
                }
            SettingsView()
                .tabItem {
                    Label {
                        Text("Settings", comment: "Tab title: notification and account settings")
                    } icon: {
                        Image(systemName: "gearshape")
                    }
                }
        }
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting()
        MainTabView()
            .environment(stores.session)
            .environment(stores.agenda)
    }
#endif
