import SwiftUI

/// The notification history (docs/app-ios.md §4), reached from the Week tab's bell: every notification the server
/// planned for the user, newest first, in a system `List` with a section per day. The end of the list asks for the
/// next page; pulling down reads the first page again. A row about an evaluation opens its detail sheet — from the
/// agenda on hand, or from the server through `Router`; a slot reminder opens its window's sheet when the agenda on
/// hand still has that window and something of it can still be booked, and is a plain row otherwise; a row about
/// an exam (1.1) opens the exam's sheet. A row of a kind this app does not know is a plain row with the server's
/// title and body. A row's route is the one a push about it carries (`PushRoute`), resolved the same way
/// (`Router.resolve`, §5.3).
struct NotificationHistoryView: View {
    @Environment(NotificationHistoryStore.self) private var history
    @Environment(AgendaStore.self) private var agenda
    @Environment(Router.self) private var router

    /// The evaluation a row opened, as an agenda item: its sheet is up.
    @State private var selectedItem: AgendaItem?
    /// The exam a row opened: its sheet is up.
    @State private var selectedExam: Exam?
    /// The row whose evaluation or exam is being looked up.
    @State private var lookingUp: NotificationItem.ID?
    /// Why the last lookup did not open anything; shown in an alert.
    @State private var lookupMessage: String?

    var body: some View {
        NotificationHistoryContent(
            sections: NotificationSections.make(items: history.items, timeZone: .current),
            loadState: history.loadState, isLoadingMore: history.isLoadingMore, hasMore: history.hasMore,
            loadMoreFailure: history.loadMoreFailure, openable: openable, lookingUp: lookingUp,
            onRetry: { Task { await history.load() } }, onLoadMore: { Task { await history.loadMore() } },
            onSelect: open
        )
        .refreshable {
            await history.load()
        }
        .navigationTitle(Text("Notifications", comment: "Week toolbar and screen title: the notification history"))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $selectedItem) { item in
            ItemDetailSheet(item: item, timeZone: .current)
        }
        .sheet(item: $selectedExam) { exam in
            ExamDetailSheet(exam: exam, timeZone: .current)
        }
        .alert(Text(verbatim: lookupMessage ?? ""), isPresented: isShowingLookupMessage) {}
        .task {
            if history.loadState == .idle {
                await history.load()
            }
        }
    }

    /// The rows that open something: every evaluation's and exam's (the server is asked when nothing on hand has
    /// it), and a slot reminder's while the agenda on hand has its window with something left to book.
    private var openable: Set<NotificationItem.ID> {
        let items = agenda.allItems
        let now = Date()
        return Set(
            history.items.filter { item in
                if item.evaluationID != nil || item.examID != nil { return true }
                guard let begin = item.slotWindowBegin else { return false }
                return Router.remainingSlotWindow(
                    begin: begin, end: item.slotWindowEnd, in: items, now: now, timeZone: .current) != nil
            }.map(\.id))
    }

    private var isShowingLookupMessage: Binding<Bool> {
        Binding {
            lookupMessage != nil
        } set: { isPresented in
            if !isPresented {
                lookupMessage = nil
            }
        }
    }

    /// A row about an evaluation: the evaluation from the agenda, or from the server around the notification's time.
    /// A row about an exam: the exam from the Home tab's list, or from the server the same way. A slot reminder:
    /// what remains of its window, from the agenda. The same path as a tapped push.
    private func open(_ item: NotificationItem) {
        guard lookingUp == nil, let route = PushRoute(item) else { return }
        lookingUp = item.id
        Task {
            let resolution = await router.resolve(route, around: item.scheduledFor)
            lookingUp = nil
            switch resolution {
            case .item(let found):
                selectedItem = found
            case .exam(let exam):
                selectedExam = exam
            case .notFound:
                lookupMessage = NotificationText.lookupMessage(.notFound, route: route)
            case .failed(let failure):
                lookupMessage = NotificationText.lookupMessage(failure, route: route)
            case .time, .week, .login, .weekTab:
                break  // a row is a button only while its window is on hand; the rest never come from a row
            }
        }
    }
}

/// The history under its navigation bar, as values (design.md §6): the day sections, the end of the list asking
/// for more, and what stands in for the rows while there are none.
struct NotificationHistoryContent: View {
    let sections: [NotificationSection]
    let loadState: NotificationHistoryStore.LoadState
    var isLoadingMore = false
    var hasMore = false
    var loadMoreFailure: APIFailure?
    /// The rows that are buttons: they open an evaluation or a slot window.
    var openable: Set<NotificationItem.ID> = []
    /// The row whose evaluation is being looked up: it shows a spinner.
    var lookingUp: NotificationItem.ID?
    var onRetry: () -> Void = {}
    var onLoadMore: () -> Void = {}
    var onSelect: (NotificationItem) -> Void = { _ in }

    @Environment(\.locale) private var locale

    private var lastItemID: NotificationItem.ID? { sections.last?.items.last?.id }

    var body: some View {
        List {
            if case .failed(let failure) = loadState, !sections.isEmpty {
                Section {
                    Label {
                        Text(verbatim: failure.message)
                    } icon: {
                        Image(systemName: FeedsContent.symbol(for: failure))
                    }
                    Button(action: onRetry) {
                        Text("Try again", comment: "Button: repeat a load that failed")
                    }
                }
            }
            ForEach(sections) { section in
                Section {
                    ForEach(section.items) { item in
                        row(item)
                            .onAppear {
                                // The last row is on screen: ask for the next page.
                                if item.id == lastItemID, hasMore, !isLoadingMore {
                                    onLoadMore()
                                }
                            }
                    }
                } header: {
                    NotificationDayHeader(day: section.day)
                }
            }
            if isLoadingMore {
                Section {
                    HStack {
                        Spacer()
                        ProgressView()
                            .accessibilityIdentifier("notifications.loadingMore")
                        Spacer()
                    }
                }
            } else if let loadMoreFailure {
                Section {
                    Label {
                        Text(verbatim: loadMoreFailure.message)
                    } icon: {
                        Image(systemName: FeedsContent.symbol(for: loadMoreFailure))
                    }
                    Button(action: onLoadMore) {
                        Text("Try again", comment: "Button: repeat a load that failed")
                    }
                }
            }
        }
        .overlay {
            if sections.isEmpty {
                placeholder
            }
        }
    }

    @ViewBuilder private func row(_ item: NotificationItem) -> some View {
        if openable.contains(item.id) {
            Button {
                onSelect(item)
            } label: {
                NotificationRow(item: item, isLookingUp: lookingUp == item.id)
            }
            .tint(.primary)
            .accessibilityIdentifier("notification.row.\(item.id)")
        } else {
            NotificationRow(item: item)
                .accessibilityIdentifier("notification.row.\(item.id)")
        }
    }

    @ViewBuilder private var placeholder: some View {
        switch loadState {
        case .idle, .loading:
            ProgressView()
        case .failed(let failure):
            ContentUnavailableView {
                Label {
                    Text("Could not load your notifications", comment: "Notification history: the first load failed")
                } icon: {
                    Image(systemName: FeedsContent.symbol(for: failure))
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
                    Text("No notifications yet", comment: "Notification history: the empty state")
                } icon: {
                    Image(systemName: "bell.slash")
                }
            } description: {
                Text(
                    "Reminders and changes to your evaluations will be listed here.",
                    comment: "Notification history, empty state: what will appear")
            }
        }
    }
}

/// "Today", "Yesterday", else the weekday and date.
struct NotificationDayHeader: View {
    let day: Date

    var body: some View {
        if Calendar.current.isDateInToday(day) {
            Text("Today", comment: "Upcoming section header; Week toolbar: back to this week, then to the current time")
        } else if Calendar.current.isDateInYesterday(day) {
            Text("Yesterday", comment: "Notification history section header")
        } else if Calendar.current.isDateInTomorrow(day) {
            Text("Tomorrow", comment: "Upcoming section header")
        } else {
            Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day())
        }
    }
}

/// Kind symbol (design.md §4.4), title in `body` with the time on the right, the body in `subheadline` on two
/// lines, and a word for a status other than sent (§4.2).
struct NotificationRow: View {
    let item: NotificationItem
    var isLookingUp = false

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(verbatim: item.title)
                            .font(.body)
                        Spacer(minLength: 8)
                        Text(verbatim: NotificationText.time(item.scheduledFor, timeZone: .current, locale: locale))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: item.body)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if let status = NotificationText.statusName(item.status) {
                        Text(verbatim: status)
                            .font(.footnote)
                            .foregroundStyle(item.status == .failed ? Color.red : Color.secondary)
                    }
                }
            } icon: {
                Image(systemName: NotificationText.symbolName(item.kind))
                    .foregroundStyle(NotificationText.isWarning(item.kind) ? Token.conflictBadge : Color.secondary)
            }
            if isLookingUp {
                ProgressView()
            }
        }
        .contentShape(Rectangle())
    }
}
