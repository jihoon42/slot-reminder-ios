import SwiftUI

/// Upcoming evaluations, slot windows and events for the next 14 days (docs/app-ios.md §4). Placeholder until step 3.
struct UpcomingView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label {
                    Text("Upcoming", comment: "Tab title: the next 14 days as a list")
                } icon: {
                    Image(systemName: "clock")
                }
            } description: {
                Text("Coming soon.", comment: "Placeholder for a screen that is not built yet")
            }
            .navigationTitle(Text("Upcoming", comment: "Tab title: the next 14 days as a list"))
        }
    }
}

#Preview {
    UpcomingView()
}
