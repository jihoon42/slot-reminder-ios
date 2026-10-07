import SwiftUI

/// The calendar feeds (docs/app-ios.md §4), reached from Settings: the active feeds as a system `List`, one row
/// each, read from the server when the screen is entered and when it is pulled down. "+" makes a feed and shows its
/// URL the one time it exists; a row leads to the feed's details, and a swipe revokes it after a confirmation.
struct FeedsView: View {
    @Environment(FeedStore.self) private var feeds

    @State private var isCreating = false
    /// The feed a swipe asked to revoke: its confirmation is up.
    @State private var revoking: Feed?
    @State private var revokeFailure: APIFailure?

    var body: some View {
        TimelineView(.everyMinute) { context in
            FeedsContent(
                feeds: feeds.feeds, loadState: feeds.loadState, now: context.date, revokeFailure: revokeFailure,
                onCreate: { isCreating = true }, onRetry: { Task { await feeds.load() } },
                onRevoke: { revoking = $0 }
            )
            .refreshable {
                await feeds.load()
            }
        }
        .navigationTitle(Text("Calendar feeds", comment: "Settings row and screen title: the ICS feeds"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    isCreating = true
                } label: {
                    Label {
                        Text("Create feed", comment: "Feeds: the button that makes a feed, and the sheet's title")
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .accessibilityIdentifier("feeds.create")
            }
        }
        .navigationDestination(for: Feed.ID.self) { id in
            FeedDetailView(feedID: id)
        }
        .sheet(isPresented: $isCreating) {
            FeedCreateSheet()
        }
        .confirmationDialog(
            Text("Revoke this feed?", comment: "Feeds: asked before a feed is revoked"),
            isPresented: isConfirmingRevoke, titleVisibility: .visible, presenting: revoking
        ) { feed in
            Button(role: .destructive) {
                revoke(feed)
            } label: {
                Text("Revoke feed", comment: "Feeds: the button that revokes a feed, and its confirmation")
            }
        } message: { _ in
            Text(
                "Calendars subscribed to this feed will no longer update.",
                comment: "Feeds, revoke confirmation: what revoking does")
        }
        .task {
            if feeds.loadState == .idle {
                await feeds.load()
            }
        }
    }

    private var isConfirmingRevoke: Binding<Bool> {
        Binding {
            revoking != nil
        } set: { isPresented in
            if !isPresented {
                revoking = nil
            }
        }
    }

    private func revoke(_ feed: Feed) {
        Task {
            revokeFailure = await feeds.revoke(id: feed.id)
        }
    }
}

/// The feeds screen under its navigation bar, as values (design.md §6): the rows, or what stands in for them —
/// a spinner for the first load, what went wrong with a way to try again, or one line and a button when there are
/// none.
struct FeedsContent: View {
    let feeds: [Feed]
    let loadState: FeedStore.LoadState
    /// The current time, for "last read 5 minutes ago".
    var now = Date()
    var revokeFailure: APIFailure?
    var onCreate: () -> Void = {}
    var onRetry: () -> Void = {}
    var onRevoke: (Feed) -> Void = { _ in }

    @Environment(\.locale) private var locale

    var body: some View {
        List {
            if case .failed(let failure) = loadState, !feeds.isEmpty {
                Section {
                    Label {
                        Text(verbatim: failure.message)
                    } icon: {
                        Image(systemName: Self.symbol(for: failure))
                    }
                    Button(action: onRetry) {
                        Text("Try again", comment: "Button: repeat a load that failed")
                    }
                }
            }
            if let revokeFailure {
                Section {
                    Label {
                        Text(verbatim: revokeFailure.message)
                    } icon: {
                        Image(systemName: Self.symbol(for: revokeFailure))
                    }
                }
            }
            if !feeds.isEmpty {
                Section {
                    ForEach(feeds) { feed in
                        NavigationLink(value: feed.id) {
                            FeedRow(feed: feed, now: now)
                        }
                        .accessibilityIdentifier("feed.row.\(feed.id)")
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) {
                                onRevoke(feed)
                            } label: {
                                Label {
                                    Text(
                                        "Revoke feed",
                                        comment: "Feeds: the button that revokes a feed, and its confirmation")
                                } icon: {
                                    Image(systemName: "trash")
                                }
                            }
                        }
                    }
                } footer: {
                    Text(
                        "A calendar app reads a feed on its own schedule, usually every few hours. The URL is shown only when the feed is made.",
                        comment: "Feeds: footer under the list")
                }
            }
        }
        .overlay {
            if feeds.isEmpty {
                placeholder
            }
        }
    }

    @ViewBuilder private var placeholder: some View {
        switch loadState {
        case .idle, .loading:
            ProgressView()
        case .failed(let failure):
            ContentUnavailableView {
                Label {
                    Text("Could not load your feeds", comment: "Feeds: the first load failed")
                } icon: {
                    Image(systemName: Self.symbol(for: failure))
                }
            } description: {
                Text(verbatim: failure.message)
            } actions: {
                Button(action: onRetry) {
                    Text("Try again", comment: "Button: repeat a load that failed")
                }
            }
        case .loaded:
            ContentUnavailableView {
                Label {
                    Text("No calendar feeds", comment: "Feeds: the account has no feed")
                } icon: {
                    Image(systemName: "calendar.badge.plus")
                }
            } description: {
                Text(
                    "A feed puts your evaluations and open slots into the Calendar app.",
                    comment: "Feeds, empty state: what a feed is for")
            } actions: {
                Button(action: onCreate) {
                    Text("Create feed", comment: "Feeds: the button that makes a feed, and the sheet's title")
                }
            }
        }
    }

    /// design.md §4.4: no network has its own symbol.
    static func symbol(for failure: APIFailure) -> String {
        failure == .network ? "wifi.slash" : "exclamationmark.triangle"
    }
}

/// What a feed includes in `body`, when it was made and last read in `subheadline`.
struct FeedRow: View {
    let feed: Feed
    let now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: FeedText.includes(feed, locale: locale))
                .font(.body)
            Text(
                "\(FeedText.created(feed.createdAt, locale: locale)) · \(FeedText.lastFetched(feed.lastFetchedAt, now: now, locale: locale))",
                comment: "Feed row subtitle: when it was created · when a calendar last read it"
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }
}
