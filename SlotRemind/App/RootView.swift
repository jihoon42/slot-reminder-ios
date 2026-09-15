import SwiftUI

/// The four tabs of docs/app-ios.md §4: Week · Upcoming · Timetable · Settings.
/// Login (step 2) will sit in front of this view; until then the app opens straight into the tabs.
struct RootView: View {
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
                        Image(systemName: "clock")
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

#Preview {
    RootView()
}
