#if DEBUG
    import SwiftUI

    /// The notification history in the states of docs/design.md §6, each light and dark: the list with its day
    /// sections, empty, loading, failed, loading its next page, and that page failed — and the one-time sheet that
    /// offers to turn notifications on. The rows are `SampleNotifications` as of the Week previews' fixed "now".
    private enum NotificationSample {
        static let now = SampleAgenda.previewNow(in: .current)

        static var items: [NotificationItem] {
            SampleNotifications.notifications(now: now, evaluationIDs: .init(cached: 1, fetched: 2), examID: 3)
                .map(NotificationItem.init)
        }

        static var firstPage: [NotificationSection] {
            NotificationSections.make(items: Array(items.prefix(12)), timeZone: .current)
        }
    }

    private struct HistoryPreview: View {
        var sections: [NotificationSection] = NotificationSample.firstPage
        var loadState = NotificationHistoryStore.LoadState.loaded
        var isLoadingMore = false
        var loadMoreFailure: APIFailure?

        var body: some View {
            NavigationStack {
                NotificationHistoryContent(
                    sections: sections, loadState: loadState, isLoadingMore: isLoadingMore, hasMore: true,
                    loadMoreFailure: loadMoreFailure,
                    openable: Set(sections.flatMap(\.items).filter { $0.evaluationID != nil }.map(\.id))
                )
                .navigationTitle(
                    Text("Notifications", comment: "Week toolbar and screen title: the notification history")
                )
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    #Preview("Notifications · list") {
        HistoryPreview()
    }

    #Preview("Notifications · list · dark") {
        HistoryPreview().preferredColorScheme(.dark)
    }

    #Preview("Notifications · empty") {
        HistoryPreview(sections: [])
    }

    #Preview("Notifications · empty · dark") {
        HistoryPreview(sections: []).preferredColorScheme(.dark)
    }

    #Preview("Notifications · loading") {
        HistoryPreview(sections: [], loadState: .loading)
    }

    #Preview("Notifications · could not load") {
        HistoryPreview(sections: [], loadState: .failed(.network))
    }

    #Preview("Notifications · loading more") {
        HistoryPreview(isLoadingMore: true)
    }

    #Preview("Notifications · loading more · dark") {
        HistoryPreview(isLoadingMore: true).preferredColorScheme(.dark)
    }

    #Preview("Notifications · next page failed") {
        HistoryPreview(loadMoreFailure: .network)
    }

    #Preview("Push permission · sheet") {
        Color.clear
            .sheet(isPresented: .constant(true)) {
                PushPermissionSheet()
            }
    }

    #Preview("Push permission · sheet · dark") {
        Color.clear
            .sheet(isPresented: .constant(true)) {
                PushPermissionSheet()
            }
            .preferredColorScheme(.dark)
    }
#endif
