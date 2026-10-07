import SwiftUI

/// One feed (docs/app-ios.md §4): when it was made and last read, what it carries, and the red button that revokes
/// it — after a confirmation. The URL is not here; it was shown once when the feed was made.
struct FeedDetailView: View {
    let feedID: Feed.ID

    @Environment(FeedStore.self) private var feeds
    @Environment(\.dismiss) private var dismiss

    @State private var isConfirmingRevoke = false
    @State private var isBusy = false
    @State private var failure: APIFailure?

    var body: some View {
        Group {
            if let feed = feeds.feed(id: feedID) {
                TimelineView(.everyMinute) { context in
                    FeedDetailContent(
                        feed: feed, now: context.date, isBusy: isBusy, failure: failure,
                        onRevoke: { isConfirmingRevoke = true })
                }
            } else {
                // Revoked here, or found gone by a reload: the screen is on its way out.
                ProgressView()
            }
        }
        .navigationTitle(Text("Feed", comment: "Feed detail screen: title"))
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            Text("Revoke this feed?", comment: "Feeds: asked before a feed is revoked"),
            isPresented: $isConfirmingRevoke, titleVisibility: .visible
        ) {
            Button(role: .destructive, action: revoke) {
                Text("Revoke feed", comment: "Feeds: the button that revokes a feed, and its confirmation")
            }
        } message: {
            Text(
                "Calendars subscribed to this feed will no longer update.",
                comment: "Feeds, revoke confirmation: what revoking does")
        }
        // A feed that is gone takes its screen with it.
        .onChange(of: feeds.feed(id: feedID) == nil) { _, isGone in
            if isGone {
                dismiss()
            }
        }
    }

    private func revoke() {
        isBusy = true
        failure = nil
        Task {
            failure = await feeds.revoke(id: feedID)
            isBusy = false
        }
    }
}

/// The feed detail screen, as values.
struct FeedDetailContent: View {
    let feed: Feed
    var now = Date()
    var isBusy = false
    var failure: APIFailure?
    var onRevoke: () -> Void = {}

    @Environment(\.locale) private var locale

    var body: some View {
        List {
            Section {
                LabeledContent {
                    Text(feed.createdAt, format: .dateTime.year().month(.abbreviated).day())
                } label: {
                    Text("Created", comment: "Feed detail row: the day the feed was made")
                }
                LabeledContent {
                    Text(verbatim: FeedText.lastFetched(feed.lastFetchedAt, now: now, locale: locale))
                } label: {
                    Text("Last read", comment: "Feed detail row: when a calendar app last fetched the feed")
                }
            }
            Section {
                ForEach(FeedText.Source.allCases, id: \.self) { source in
                    let isIncluded = source.isIncluded(in: feed)
                    HStack {
                        Text(verbatim: source.name)
                            .foregroundStyle(isIncluded ? .primary : .secondary)
                        Spacer()
                        if isIncluded {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Token.accent)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(isIncluded ? .isSelected : [])
                }
            } header: {
                Text("Include", comment: "Feed sheet: header over the switches for what the feed carries")
            }
            Section {
                Button(role: .destructive, action: onRevoke) {
                    HStack {
                        Text("Revoke feed", comment: "Feeds: the button that revokes a feed, and its confirmation")
                        if isBusy {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(isBusy)
                .accessibilityIdentifier("feed.revoke")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        "The URL stops working at once; a feed cannot be turned back on. Make a new one instead.",
                        comment: "Feed detail: footer under the revoke button")
                    if let failure {
                        IssueLine(message: failure.message)
                    }
                }
            }
        }
    }
}
