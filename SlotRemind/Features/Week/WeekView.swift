import SwiftUI

/// Weekly grid (docs/app-ios.md §4, §7). Placeholder until step 3.
struct WeekView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label {
                    Text("Week", comment: "Tab title: the weekly grid")
                } icon: {
                    Image(systemName: "calendar")
                }
            } description: {
                Text("Coming soon.", comment: "Placeholder for a screen that is not built yet")
            }
            .navigationTitle(Text("Week", comment: "Tab title: the weekly grid"))
        }
    }
}

#Preview {
    WeekView()
}
