import SwiftUI

/// The sheet that writes a class (docs/app-ios.md §4): a new one in a set, or one the set has. "Save" sends the
/// whole class — `createTimetableItem` or `replaceTimetableItem` — and the sheet closes when the server has stored
/// it; when it has not, the form stays as it is and says why, where it went wrong. "Cancel" asks before it throws
/// changes away, and the sheet cannot be swiped down while there are any.
struct TimetableItemEditor: View {
    /// The set the class is in.
    let timetable: Timetable
    /// nil for a new class.
    let item: TimetableItem?
    /// Called once the server has stored or deleted the class, before the sheet closes: a detail sheet under this
    /// one closes with it.
    var onFinished: () -> Void = {}

    @Environment(SessionStore.self) private var session
    @Environment(TimetableStore.self) private var timetables
    @Environment(\.dismiss) private var dismiss

    @State private var draft: TimetableItemDraft
    @State private var errors = ItemFormErrors()
    /// Counts the saves that failed: the form scrolls to what went wrong each time.
    @State private var failures = 0
    @State private var isBusy = false
    @State private var isConfirmingDiscard = false
    @State private var isConfirmingDelete = false
    /// The form as it was opened: what "Cancel" goes back to.
    private let original: TimetableItemDraft

    /// - Parameter firstCell: the one cell a new class starts with — the spot the grid was pressed on; Monday
    ///   morning when nil.
    init(
        timetable: Timetable, item: TimetableItem?, firstCell: CellTime? = nil, onFinished: @escaping () -> Void = {}
    ) {
        self.timetable = timetable
        self.item = item
        self.onFinished = onFinished
        let draft =
            item.map(TimetableItemDraft.init)
            ?? TimetableItemDraft(newIn: timetable, firstCell: firstCell ?? TimetableItemDraft.firstCell)
        original = draft
        _draft = State(initialValue: draft)
    }

    private var hasChanges: Bool { draft.differs(from: original) }

    var body: some View {
        NavigationStack {
            TimetableItemForm(
                draft: $draft, errors: errors, failures: failures, isEditing: item != nil,
                onDelete: { isConfirmingDelete = true }
            )
            .disabled(isBusy)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(action: cancel) {
                        Text("Cancel", comment: "Button: close without doing anything")
                    }
                    .disabled(isBusy)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isBusy {
                        ProgressView()
                    } else {
                        Button(action: save) {
                            Text("Save", comment: "Editor sheets: send what the form holds to the server")
                        }
                        .accessibilityIdentifier("timetable.item.save")
                    }
                }
            }
            .confirmationDialog(
                Text("Discard your changes?", comment: "Class editor: asked when Cancel would lose edits"),
                isPresented: $isConfirmingDiscard, titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    dismiss()
                } label: {
                    Text("Discard changes", comment: "Class editor: confirm closing without saving")
                }
                Button(role: .cancel) {
                } label: {
                    Text("Keep editing", comment: "Class editor: go back to the form instead of discarding")
                }
            }
            .confirmationDialog(
                Text("Delete this weekly event?", comment: "Class editor: asked before a weekly event is deleted"),
                isPresented: $isConfirmingDelete, titleVisibility: .visible
            ) {
                Button(role: .destructive, action: delete) {
                    Text(
                        "Delete weekly event",
                        comment: "Class editor: the button that deletes the weekly event, and its confirmation")
                }
            }
        }
        .interactiveDismissDisabled(hasChanges || isBusy)
        // An edit takes away what was said about the field it touched.
        .onChange(of: draft) { old, new in
            errors = errors.remaining(after: old, changedTo: new)
        }
    }

    private var title: Text {
        if item == nil {
            Text("New weekly event", comment: "Class editor: title of the sheet that adds a weekly event")
        } else {
            Text("Edit weekly event", comment: "Class editor: title of the sheet that changes a weekly event")
        }
    }

    private func cancel() {
        if hasChanges {
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }

    /// What can be told is wrong is said without asking the server; otherwise the class is sent, and a failure
    /// goes where it belongs in the form (`ItemFormErrors`), which keeps everything typed.
    private func save() {
        let localErrors = draft.localErrors
        guard localErrors.isEmpty else {
            show(localErrors)
            return
        }
        guard let user = session.state.user else { return }
        let sent = draft
        isBusy = true
        Task {
            let result = await timetables.saveItem(sent.input, id: item?.id, in: timetable.id, user: user)
            isBusy = false
            switch result {
            case .success:
                finish()
            case .failure(let failure):
                show(ItemFormErrors(failure, sent: sent))
            }
        }
    }

    private func show(_ errors: ItemFormErrors) {
        self.errors = errors
        failures += 1
    }

    private func delete() {
        guard let item, let user = session.state.user else { return }
        isBusy = true
        Task {
            let failure = await timetables.deleteItem(id: item.id, in: timetable.id, user: user)
            isBusy = false
            if let failure {
                show(ItemFormErrors(failure, sent: draft))
            } else {
                finish()
            }
        }
    }

    private func finish() {
        onFinished()
        dismiss()
    }
}

/// The class editor's form, as values (design.md §6): the editor fills it from what is being written, previews
/// pass each state. System `Form` rows throughout (§1, §3): the title and the notes, the colour, then the cells —
/// "times and places", as Everytime calls them.
struct TimetableItemForm: View {
    @Binding var draft: TimetableItemDraft
    var errors = ItemFormErrors()
    /// Changes when a save has failed: the form then scrolls to the first thing that is wrong, which may be off
    /// the screen — a cell far down, or the line over the form.
    var failures = 0
    /// Whether the class exists: it can then be deleted from here.
    var isEditing = false
    var onDelete: () -> Void = {}

    var body: some View {
        ScrollViewReader { proxy in
            form
                .onChange(of: failures) {
                    guard let place = errors.firstPlace(in: draft) else { return }
                    // A turn later: the row that says it has to be in the list first.
                    Task { @MainActor in
                        withAnimation {
                            proxy.scrollTo(place, anchor: .center)
                        }
                    }
                }
        }
    }

    private var form: some View {
        Form {
            if !errors.general.isEmpty {
                Section {
                    ForEach(errors.general, id: \.self) { issue in
                        FormIssueText(issue: issue)
                    }
                }
                .id(ItemFormErrors.Place.general)
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $draft.title) {
                        Text("Title", comment: "Class editor: the field for the name of the class")
                    }
                    .accessibilityIdentifier("timetable.item.title")
                    if let issue = errors.title {
                        FormIssueText(issue: issue)
                    }
                }
                .id(ItemFormErrors.Place.title)
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $draft.memo, axis: .vertical) {
                        Text("Notes", comment: "Detail sheet row: the user's own note on an event")
                    }
                    .lineLimit(2...8)
                    if let issue = errors.memo {
                        FormIssueText(issue: issue)
                    }
                }
                .id(ItemFormErrors.Place.memo)
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    ColorChoiceGrid(selection: $draft.color)
                    if let issue = errors.color {
                        FormIssueText(issue: issue)
                    }
                }
                .id(ItemFormErrors.Place.color)
            } header: {
                Text("Color", comment: "Class editor: header over the color circles")
            }
            Section {
                ForEach($draft.cells) { $cell in
                    CellEditor(
                        cell: $cell, issues: errors.cells[cell.id] ?? [],
                        onDelete: draft.canRemoveCell ? { remove(cell.id) } : nil)
                }
                Button {
                    withAnimation {
                        draft.addCell()
                    }
                } label: {
                    Label {
                        Text("Add time", comment: "Class editor: adds another day and time to the class")
                    } icon: {
                        Image(systemName: "plus")
                    }
                }
                .disabled(!draft.canAddCell)
                .accessibilityIdentifier("timetable.item.addTime")
            } header: {
                Text("Times and places", comment: "Class editor: header over the days, times and locations of a class")
            } footer: {
                if let issue = errors.times {
                    FormIssueText(issue: issue)
                        .id(ItemFormErrors.Place.times)
                }
            }
            if isEditing {
                Section {
                    Button(role: .destructive, action: onDelete) {
                        Text(
                            "Delete weekly event",
                            comment: "Class editor: the button that deletes the weekly event, and its confirmation")
                    }
                }
            }
        }
    }

    private func remove(_ id: Int) {
        withAnimation {
            draft.removeCell(id: id)
        }
    }
}

/// The colours a class or an event can have, in two rows (docs/app-ios.md §4): no colour — the kind's default
/// look — and the palette's first four, then its other four under them. A circle is 28 pt in a touch target of 44 pt (design.md §4.3); the
/// chosen one carries a check mark, and VoiceOver hears each by its colour's name. A colour that is in neither row
/// (another client stored it) leaves every circle unchecked.
struct ColorChoiceGrid: View {
    @Binding var selection: ColorChoice
    /// What the "no colour" circle shows: a class's default fill, or the outline colour of an event.
    var standardFill: Color = Token.blockClassDefault

    private static let circleSize: CGFloat = 28
    private static let targetSize: CGFloat = 44
    private static let perRow = 4

    var body: some View {
        Grid(horizontalSpacing: 0, verticalSpacing: 0) {
            GridRow {
                swatch(.standard)
                ForEach(0..<Self.perRow, id: \.self) { index in
                    swatch(.palette(index))
                }
            }
            GridRow {
                // Under "no colour" there is nothing: the palette's eight stand together.
                Color.clear
                    .gridCellUnsizedAxes([.horizontal, .vertical])
                ForEach(Self.perRow..<Token.palette.count, id: \.self) { index in
                    swatch(.palette(index))
                }
            }
        }
    }

    private func swatch(_ choice: ColorChoice) -> some View {
        let isSelected = selection == choice
        var paletteIndex: Int?
        if case .palette(let index) = choice {
            paletteIndex = index
        }
        return Button {
            selection = choice
        } label: {
            Circle()
                .fill(paletteIndex.map { Token.palette[$0].color } ?? standardFill)
                .overlay {
                    Circle().strokeBorder(Color(uiColor: .separator))
                }
                .overlay {
                    if isSelected {
                        Image(systemName: "checkmark")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(.primary)
                    }
                }
                .frame(width: Self.circleSize, height: Self.circleSize)
                .frame(width: Self.targetSize, height: Self.targetSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: TimetableText.colorName(paletteIndex: paletteIndex)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
