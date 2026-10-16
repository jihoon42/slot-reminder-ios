import SwiftUI

/// What a block or an all-day chip of the grid, or a row of the Upcoming list, opens (docs/app-ios.md §4): a
/// summary drawn here — the kind, the title, when and how long, the user's role, how many classes or events it
/// overlaps — over a system list with the rest (design.md §3). Evaluations and slots are 42's and cannot be
/// changed; a class or an event has "Edit", which opens its editor over this sheet, and both close together once
/// the editor has saved or deleted.
struct ItemDetailSheet: View {
    let item: AgendaItem
    /// The display zone of the grid the item was picked from.
    var timeZone: TimeZone = .current

    @Environment(SessionStore.self) private var session
    @Environment(TimetableStore.self) private var timetables
    @Environment(\.dismiss) private var dismiss

    /// The editor "Edit" opened.
    @State private var editing: DetailEditing?
    /// The timetables are being read to find the class.
    @State private var isFindingClass = false
    /// Why the class could not be found; shown in an alert.
    @State private var problem: APIFailure?
    /// The editor saved or deleted: this sheet closes once the editor is down.
    @State private var isFinished = false

    /// Which editor a class or event opens.
    private enum DetailEditing: Identifiable {
        case event(PersonalEvent)
        case classItem(Timetable, TimetableItem)

        var id: String {
            switch self {
            case .event(let event): "event:\(event.id)"
            case .classItem(_, let item): "class:\(item.id)"
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // The row keeps the list's insets: its cell is cut to the section's rounded corners, and
                    // content laid out to the cell's edge loses what falls in them.
                    ItemDetailSummary(item: item, timeZone: timeZone)
                        .listRowBackground(Color.clear)
                }
                switch item {
                case .evaluation(let evaluation):
                    EvaluationDetailView(evaluation: evaluation, timeZone: timeZone)
                case .slotWindow(let window):
                    SlotWindowDetailView(window: window, timeZone: timeZone)
                case .classOccurrence(let occurrence):
                    PlaceAndNotes(location: occurrence.location, memo: nil)
                case .event(let event):
                    PlaceAndNotes(location: event.location, memo: event.memo)
                }
            }
            // The summary is the sheet's heading: it sits right under the bar, not a section's gap below it.
            .contentMargins(.top, 8, for: .scrollContent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canEdit {
                    ToolbarItem(placement: .topBarLeading) {
                        if isFindingClass {
                            ProgressView()
                        } else {
                            Button(action: edit) {
                                Text("Edit", comment: "Detail sheet: opens the editor of the class or event")
                            }
                            .accessibilityIdentifier("detail.edit")
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done", comment: "Detail sheet: close it")
                    }
                    .accessibilityIdentifier("detail.done")
                }
            }
            .sheet(item: $editing, onDismiss: closeIfFinished) { editing in
                switch editing {
                case .event(let event):
                    EventEditor(
                        event: event, allDayZone: session.state.user?.timeZone ?? timeZone, timeZone: timeZone,
                        onFinished: { isFinished = true })
                case .classItem(let timetable, let item):
                    TimetableItemEditor(timetable: timetable, item: item, onFinished: { isFinished = true })
                }
            }
            .alert(Text(verbatim: problem?.message ?? ""), isPresented: isShowingProblem) {}
        }
        .presentationDetents([.medium, .large])
    }

    /// Classes and events are the user's own; evaluations and slot windows are 42's.
    private var canEdit: Bool {
        item.kind == .classOccurrence || item.kind == .event
    }

    private var isShowingProblem: Binding<Bool> {
        Binding {
            problem != nil
        } set: { isPresented in
            if !isPresented {
                problem = nil
            }
        }
    }

    /// An event opens its editor at once; a class is looked up in its timetable, which is read first when the
    /// list is not loaded or no longer has it.
    private func edit() {
        switch item {
        case .event(let event):
            editing = .event(event)
        case .classOccurrence(let occurrence):
            Task { await editClass(occurrence) }
        case .evaluation, .slotWindow:
            break
        }
    }

    private func editClass(_ occurrence: ClassOccurrence) async {
        if let found = classEditing(for: occurrence) {
            editing = found
            return
        }
        isFindingClass = true
        await timetables.load()
        isFindingClass = false
        if let found = classEditing(for: occurrence) {
            editing = found
        } else if case .failed(let failure) = timetables.loadState {
            problem = failure
        } else {
            problem = .notFound
        }
    }

    private func classEditing(for occurrence: ClassOccurrence) -> DetailEditing? {
        guard
            let timetable = timetables.set(id: occurrence.timetableID),
            let item = timetable.items.first(where: { $0.id == occurrence.itemID })
        else {
            return nil
        }
        return .classItem(timetable, item)
    }

    private func closeIfFinished() {
        if isFinished {
            dismiss()
        }
    }
}

/// The top of the sheet (design.md §3, §4.2): the kind's symbol and the title in `title2`, the time in `headline`,
/// then how long it lasts — with the user's role, as a whole word, for an evaluation — and the number of classes
/// and events it overlaps.
struct ItemDetailSummary: View {
    let item: AgendaItem
    let timeZone: TimeZone

    @Environment(\.locale) private var locale

    var body: some View {
        DetailSummary(
            symbol: item.kind.symbolName, tint: item.isIntraItem ? Token.accent : Color.secondary,
            title: item.displayTitle, timeRange: DetailText.timeRange(of: item, timeZone: timeZone, locale: locale),
            length: length, conflictCount: item.conflicts.count)
    }

    private var length: Text {
        let length = DetailText.length(of: item, locale: locale)
        if case .evaluation(let evaluation) = item {
            return Text(
                "\(length) · \(evaluation.role.localizedName)",
                comment: "Detail sheet summary of an evaluation: how long it lasts · the user's role")
        }
        return Text(verbatim: length)
    }
}

/// The summary itself, as values: the agenda's items and the exams (1.1) share it.
struct DetailSummary: View {
    let symbol: String
    let tint: Color
    let title: String
    let timeRange: String
    let length: Text
    /// How many classes and events the item overlaps; the line is left out at 0.
    let conflictCount: Int
    var identifier = "detail.summary"

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: symbol)
                    .foregroundStyle(tint)
                Text(verbatim: title)
            }
            .font(.title2.weight(.semibold))
            Text(verbatim: timeRange)
                .font(.headline)
            length
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if conflictCount > 0 {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Token.conflictBadge)
                    Text(
                        "\(conflictCount) conflicts",
                        comment: "Detail sheet summary: how many classes and events the evaluation or slot overlaps")
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }
}

/// The classes and events the server found overlapping a 42 item (`conflicts`), one row each; nothing when there
/// are none.
struct DetailConflictsSection: View {
    let conflicts: [ConflictRef]
    let timeZone: TimeZone

    @Environment(\.locale) private var locale

    var body: some View {
        if !conflicts.isEmpty {
            Section {
                ForEach(Array(conflicts.enumerated()), id: \.offset) { _, conflict in
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(verbatim: conflict.title)
                            Text(
                                verbatim: DetailText.timeRange(
                                    from: conflict.startsAt, to: conflict.endsAt, timeZone: timeZone, locale: locale)
                            )
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: conflict.kind.symbolName)
                    }
                }
            } header: {
                Text(
                    "Conflicts",
                    comment: "Detail sheet: header over the classes and events an evaluation or slot window overlaps")
            }
        }
    }
}

/// A row that leaves the app for a page of the 42 intra (design.md §4.4).
struct IntraLinkRow: View {
    let url: URL
    let title: Text

    var body: some View {
        Link(destination: url) {
            Label {
                title
            } icon: {
                Image(systemName: "arrow.up.right.square")
            }
        }
    }
}

/// What a class or a personal event has beyond its title and time: where it is, and the user's own note.
private struct PlaceAndNotes: View {
    let location: String?
    let memo: String?

    var body: some View {
        let location = location.flatMap { $0.isEmpty ? nil : $0 }
        let memo = memo.flatMap { $0.isEmpty ? nil : $0 }
        if location != nil || memo != nil {
            Section {
                if let location {
                    LabeledContent {
                        Text(verbatim: location)
                    } label: {
                        Text("Location", comment: "Detail sheet row: where a class or event takes place")
                    }
                }
                if let memo {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Notes", comment: "Detail sheet row: the user's own note on an event")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text(verbatim: memo)
                    }
                }
            }
        }
    }
}
