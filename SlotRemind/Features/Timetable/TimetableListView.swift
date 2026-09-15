import SwiftUI

/// Timetable sets and their classes (docs/app-ios.md §4). Placeholder until step 4.
struct TimetableListView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label {
                    Text("Timetable", comment: "Tab title: weekly class timetables")
                } icon: {
                    Image(systemName: "tablecells")
                }
            } description: {
                Text("Coming soon.", comment: "Placeholder for a screen that is not built yet")
            }
            .navigationTitle(Text("Timetable", comment: "Tab title: weekly class timetables"))
        }
    }
}

#Preview {
    TimetableListView()
}
