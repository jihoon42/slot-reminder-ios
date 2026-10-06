import SwiftUI

/// The Timetable tab (docs/app-ios.md §4): the timetable sets, grouped by where they stand against today — in use,
/// coming up, past — each leading to its classes. The sets are read from the server whenever the tab is entered
/// and when the list is pulled down; nothing is kept on disk. "+" makes a set and goes straight into it.
struct TimetableListView: View {
    @Environment(TimetableStore.self) private var timetables

    /// The sets on the navigation stack, by id: at most one.
    @State private var path: [Int64] = []
    @State private var isCreating = false

    var body: some View {
        NavigationStack(path: $path) {
            // "Today" moves on at midnight, and with it a set from one section to the next.
            TimelineView(.everyMinute) { context in
                TimetableListContent(
                    sections: TimetableSections.make(
                        sets: timetables.sets, today: LocalDate(context.date, in: .current)),
                    loadState: timetables.loadState,
                    onCreate: { isCreating = true },
                    onRetry: { Task { await timetables.load() } }
                )
                .refreshable {
                    await timetables.load()
                }
            }
            .navigationTitle(Text("Timetable", comment: "Tab title: weekly class timetables"))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        isCreating = true
                    } label: {
                        Label {
                            Text("New timetable", comment: "Timetable sheet: title when it creates a timetable")
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .navigationDestination(for: Int64.self) { id in
                TimetableSetView(timetableID: id)
            }
            .sheet(isPresented: $isCreating) {
                TimetableSetEditor(timetable: nil) { created in
                    path = [created.id]
                }
            }
        }
        .task {
            await timetables.load()
        }
        // A set that is gone — deleted here, or found deleted by a reload — takes its screen with it.
        .onChange(of: timetables.sets.map(\.id)) { _, ids in
            path.removeAll { !ids.contains($0) }
        }
    }
}

/// The Timetable tab under its navigation bar, as values (design.md §6): the sections, or what stands in for them
/// while there are none — a spinner for the first load, what went wrong with a way to try again, or one line and a
/// button when the account has no timetable.
struct TimetableListContent: View {
    let sections: [TimetableSection]
    let loadState: TimetableStore.LoadState
    var onCreate: () -> Void = {}
    var onRetry: () -> Void = {}

    @Environment(\.locale) private var locale

    var body: some View {
        List {
            // A reload that failed leaves the sets it could not replace, and says so above them.
            if case .failed(let failure) = loadState, !sections.isEmpty {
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
            ForEach(sections) { section in
                Section {
                    ForEach(section.sets) { timetable in
                        NavigationLink(value: timetable.id) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: timetable.name)
                                    .font(.body)
                                Text(
                                    verbatim: TimetableText.period(
                                        from: timetable.validFrom, to: timetable.validTo, locale: locale)
                                )
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("timetable.set.\(timetable.id)")
                    }
                } header: {
                    Text(verbatim: TimetableText.periodName(section.period))
                }
            }
        }
        .overlay {
            if sections.isEmpty {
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
                    Text("Could not load your timetables", comment: "Timetable list: the first load failed")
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
                    Text("No timetables yet", comment: "Timetable list: the account has no timetable")
                } icon: {
                    Image(systemName: "tablecells")
                }
            } actions: {
                Button(action: onCreate) {
                    Text("Create timetable", comment: "Timetable list, empty: the button that makes the first one")
                }
            }
        }
    }

    /// design.md §4.4: no network has its own symbol.
    private static func symbol(for failure: APIFailure) -> String {
        failure == .network ? "wifi.slash" : "exclamationmark.triangle"
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting(options: UITestOptions(startsSignedIn: true))
        TimetableListView()
            .environment(stores: stores)
    }
#endif
