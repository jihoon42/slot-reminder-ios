import SwiftUI

/// One timetable set (docs/app-ios.md §4): its classes, in the order of their first cell of the week, under the
/// set's period. A class opens its editor; the toolbar adds a class and opens the set's own sheet — name, period,
/// delete. Pull down to read the sets again.
struct TimetableSetView: View {
    let timetableID: Int64

    @Environment(TimetableStore.self) private var timetables
    @State private var editing: Editing?
    @State private var isShowingDetails = false

    /// What the class editor is open on.
    private enum Editing: Identifiable {
        case new
        case item(TimetableItem)

        var id: Int64 {
            switch self {
            case .new: -1
            case .item(let item): item.id
            }
        }

        var item: TimetableItem? {
            if case .item(let item) = self { return item }
            return nil
        }
    }

    var body: some View {
        if let timetable = timetables.set(id: timetableID) {
            TimetableSetContent(
                timetable: timetable, onAdd: { editing = .new }, onSelect: { editing = .item($0) }
            )
            .refreshable {
                await timetables.load()
            }
            .navigationTitle(Text(verbatim: timetable.name))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button {
                        isShowingDetails = true
                    } label: {
                        Label {
                            Text(
                                "Timetable details",
                                comment: "Timetable sheet: title when it changes a timetable; also its button")
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                    }
                    Button {
                        editing = .new
                    } label: {
                        Label {
                            Text(
                                "Add weekly event",
                                comment: "Timetable screen: the button that adds a weekly event to it")
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            .sheet(item: $editing) { editing in
                TimetableItemEditor(timetable: timetable, item: editing.item)
            }
            .sheet(isPresented: $isShowingDetails) {
                TimetableSetEditor(timetable: timetable)
            }
        } else {
            // Deleted — here or elsewhere — a moment before the list takes this screen away.
            ContentUnavailableView {
                Text(verbatim: APIFailure.notFound.message)
            }
        }
    }
}

/// A set's screen under its navigation bar, as values (design.md §6).
struct TimetableSetContent: View {
    let timetable: Timetable
    var onAdd: () -> Void = {}
    var onSelect: (TimetableItem) -> Void = { _ in }

    @Environment(\.locale) private var locale

    var body: some View {
        List {
            Section {
                ForEach(TimetableSections.sortedItems(timetable.items)) { item in
                    Button {
                        onSelect(item)
                    } label: {
                        TimetableItemRow(item: item)
                    }
                    // A row that opens a sheet reads as content, not as a link in the accent colour.
                    .tint(.primary)
                    .accessibilityIdentifier("timetable.item.\(item.id)")
                }
            } header: {
                Text(
                    verbatim: TimetableText.period(from: timetable.validFrom, to: timetable.validTo, locale: locale))
            }
        }
        .overlay {
            if timetable.items.isEmpty {
                ContentUnavailableView {
                    Label {
                        Text("No weekly events yet", comment: "Timetable screen: the timetable has no weekly events")
                    } icon: {
                        Image(systemName: "book")
                    }
                } actions: {
                    Button(action: onAdd) {
                        Text("Add weekly event", comment: "Timetable screen: the button that adds a weekly event to it")
                    }
                }
            }
        }
    }
}

/// A class in its set's list: a dot in its colour, the title, its cells on a line and where it takes place.
struct TimetableItemRow: View {
    let item: TimetableItem

    @Environment(\.locale) private var locale

    private static let dotSize: CGFloat = 12

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: item.title)
                    .font(.body)
                Group {
                    Text(verbatim: TimetableText.cellsSummary(item, locale: locale))
                    if let place = TimetableText.locationSummary(item, locale: locale) {
                        Text(verbatim: place)
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
        } icon: {
            Circle()
                .fill(Token.classColor(hex: item.color) ?? Token.blockClassDefault)
                .overlay {
                    Circle().strokeBorder(Color(uiColor: .separator))
                }
                .frame(width: Self.dotSize, height: Self.dotSize)
                .accessibilityHidden(true)
        }
    }
}
