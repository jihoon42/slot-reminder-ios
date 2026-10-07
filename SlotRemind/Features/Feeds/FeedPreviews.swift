#if DEBUG
    import SwiftUI

    /// The feed screens in the states of docs/design.md §6, each light and dark: the list empty, with feeds,
    /// loading and failed; the sheet before and after the feed is made (the URL, once); a feed's details.
    private enum FeedSample {
        static let now = SampleAgenda.previewNow(in: .current)

        static let feeds = [
            Feed(
                id: 1, createdAt: now.addingTimeInterval(-20 * 86_400), lastFetchedAt: now.addingTimeInterval(-7 * 60),
                includesEvaluations: true, includesSlots: true, includesTimetable: false, includesPersonal: false),
            Feed(
                id: 2, createdAt: now.addingTimeInterval(-86_400), lastFetchedAt: nil, includesEvaluations: true,
                includesSlots: false, includesTimetable: true, includesPersonal: true),
        ]

        /// Plainly made up — the test host and a word for a token. A feed URL is a credential, so nothing that
        /// looks like one of the real server's goes into the code.
        static let created = FeedCreated(
            feed: feeds[1],
            url: URL(string: "https://uitest.invalid/v1/feeds/preview-feed-token.ics") ?? URL(filePath: "/"))
    }

    private struct ListPreview: View {
        var feeds: [Feed] = FeedSample.feeds
        var loadState = FeedStore.LoadState.loaded

        var body: some View {
            NavigationStack {
                FeedsContent(feeds: feeds, loadState: loadState, now: FeedSample.now)
                    .navigationTitle(Text("Calendar feeds", comment: "Settings row and screen title: the ICS feeds"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    private struct CreatePreview: View {
        @State var input = FeedInput()
        var failure: APIFailure?

        var body: some View {
            NavigationStack {
                FeedCreateForm(input: $input, failure: failure)
                    .navigationTitle(Text(verbatim: "Create feed"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    #Preview("Feeds · list") {
        ListPreview()
    }

    #Preview("Feeds · list · dark") {
        ListPreview().preferredColorScheme(.dark)
    }

    #Preview("Feeds · empty") {
        ListPreview(feeds: [])
    }

    #Preview("Feeds · empty · dark") {
        ListPreview(feeds: []).preferredColorScheme(.dark)
    }

    #Preview("Feeds · loading") {
        ListPreview(feeds: [], loadState: .loading)
    }

    #Preview("Feeds · could not load") {
        ListPreview(feeds: [], loadState: .failed(.network))
    }

    #Preview("Feed · create") {
        CreatePreview()
    }

    #Preview("Feed · create · dark") {
        CreatePreview().preferredColorScheme(.dark)
    }

    #Preview("Feed · create · no feeds on this server") {
        CreatePreview(failure: .serviceUnavailable)
    }

    #Preview("Feed · URL") {
        NavigationStack {
            FeedURLContent(created: FeedSample.created)
                .navigationTitle(Text(verbatim: "Feed URL"))
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    #Preview("Feed · URL · dark") {
        NavigationStack {
            FeedURLContent(created: FeedSample.created)
                .navigationTitle(Text(verbatim: "Feed URL"))
                .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }

    #Preview("Feed · URL · copied") {
        NavigationStack {
            FeedURLContent(created: FeedSample.created, didCopy: true)
                .navigationTitle(Text(verbatim: "Feed URL"))
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    #Preview("Feed · detail") {
        NavigationStack {
            FeedDetailContent(feed: FeedSample.feeds[0], now: FeedSample.now)
                .navigationTitle(Text(verbatim: "Feed"))
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    #Preview("Feed · detail · dark") {
        NavigationStack {
            FeedDetailContent(feed: FeedSample.feeds[0], now: FeedSample.now)
                .navigationTitle(Text(verbatim: "Feed"))
                .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
    }
#endif
