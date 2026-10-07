import SwiftUI

/// The sheet that writes a personal event (docs/app-ios.md §4): a new one from a spot in the grid, or one the
/// agenda has. "Save" sends the whole event — `createEvent` or `updateEvent` — and the sheet closes when the server
/// has stored it; when it has not, the form stays as it is and says why, where it went wrong. "Cancel" asks before
/// it throws changes away, and the sheet cannot be swiped down while there are any.
struct EventEditor: View {
    /// nil for a new event.
    let event: PersonalEvent?
    /// The zone the server keeps for the user: an all-day event is bounded by its midnights (§5.4).
    let allDayZone: TimeZone
    /// Called once the server has stored or deleted the event, before the sheet closes: a detail sheet under this
    /// one closes with it.
    var onFinished: () -> Void = {}

    @Environment(SessionStore.self) private var session
    @Environment(EventStore.self) private var events
    @Environment(\.dismiss) private var dismiss

    @State private var draft: EventDraft
    @State private var errors = EventFormErrors()
    /// Counts the saves that failed: the form scrolls to what went wrong each time.
    @State private var failures = 0
    @State private var isBusy = false
    @State private var isConfirmingDiscard = false
    @State private var isConfirmingDelete = false
    /// The form as it was opened: what "Cancel" goes back to.
    private let original: EventDraft

    /// - Parameters:
    ///   - suggestedStart: where a new event begins — the spot the grid was pressed on — for an hour.
    ///   - timeZone: the device's zone, which the pickers show times in.
    init(
        event: PersonalEvent?, suggestedStart: Date = Date(), allDayZone: TimeZone, timeZone: TimeZone = .current,
        onFinished: @escaping () -> Void = {}
    ) {
        self.event = event
        self.allDayZone = allDayZone
        self.onFinished = onFinished
        let draft =
            event.map { EventDraft($0, timeZone: timeZone, allDayZone: allDayZone) }
            ?? EventDraft(newFrom: suggestedStart, timeZone: timeZone)
        original = draft
        _draft = State(initialValue: draft)
    }

    private var hasChanges: Bool { draft.differs(from: original) }

    var body: some View {
        NavigationStack {
            EventForm(
                draft: $draft, errors: errors, failures: failures, isEditing: event != nil,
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
                        .accessibilityIdentifier("event.save")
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
                Text("Delete this event?", comment: "Event editor: asked before an event is deleted"),
                isPresented: $isConfirmingDelete, titleVisibility: .visible
            ) {
                Button(role: .destructive, action: delete) {
                    Text(
                        "Delete event", comment: "Event editor: the button that deletes the event, and its confirmation"
                    )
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
        if event == nil {
            Text("New event", comment: "Event editor: title of the sheet that adds an event")
        } else {
            Text("Edit event", comment: "Event editor: title of the sheet that changes an event")
        }
    }

    private func cancel() {
        if hasChanges {
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }

    /// What can be told is wrong is said without asking the server; otherwise the event is sent, and a failure
    /// goes where it belongs in the form (`EventFormErrors`).
    private func save() {
        let localErrors = draft.localErrors
        guard localErrors.isEmpty else {
            show(localErrors)
            return
        }
        guard let user = session.state.user else { return }
        let input = draft.input(allDayZone: allDayZone)
        isBusy = true
        Task {
            let result: Result<PersonalEvent, APIFailure>
            if let event {
                result = await events.update(id: event.id, input, user: user)
            } else {
                result = await events.create(input, user: user)
            }
            isBusy = false
            switch result {
            case .success:
                finish()
            case .failure(let failure):
                show(EventFormErrors(failure))
            }
        }
    }

    private func delete() {
        guard let event, let user = session.state.user else { return }
        isBusy = true
        Task {
            let failure = await events.delete(id: event.id, user: user)
            isBusy = false
            if let failure {
                show(EventFormErrors(failure))
            } else {
                finish()
            }
        }
    }

    private func show(_ errors: EventFormErrors) {
        self.errors = errors
        failures += 1
    }

    private func finish() {
        onFinished()
        dismiss()
    }
}

/// The event editor's form, as values (design.md §6): the editor fills it from what is being written, previews
/// pass each state. System `Form` rows throughout (§1, §3): the title and the place, the all-day switch with the
/// two bounds under it — days when it is on, days and times when it is off — the notes, then the colour.
struct EventForm: View {
    @Binding var draft: EventDraft
    var errors = EventFormErrors()
    /// Changes when a save has failed: the form then scrolls to the first thing that is wrong.
    var failures = 0
    /// Whether the event exists: it can then be deleted from here.
    var isEditing = false
    /// The device's zone, which the pickers show times in.
    var timeZone: TimeZone = .current
    var onDelete: () -> Void = {}

    var body: some View {
        ScrollViewReader { proxy in
            form
                .onChange(of: failures) {
                    guard let place = errors.firstPlace else { return }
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
                .id(EventFormErrors.Place.general)
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $draft.title) {
                        Text("Title", comment: "Class editor: the field for the name of the class")
                    }
                    .accessibilityIdentifier("event.title")
                    if let issue = errors.title {
                        FormIssueText(issue: issue)
                    }
                }
                .id(EventFormErrors.Place.title)
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $draft.location) {
                        Text("Location", comment: "Detail sheet row: where a class or event takes place")
                    }
                    .accessibilityIdentifier("event.location")
                    if let issue = errors.location {
                        FormIssueText(issue: issue)
                    }
                }
                .id(EventFormErrors.Place.location)
            }
            Section {
                Toggle(isOn: allDay) {
                    Text("All-day", comment: "Event editor: the switch that makes the event last whole days")
                }
                .accessibilityIdentifier("event.allDay")
                if draft.isAllDay {
                    DatePicker(selection: firstDay, displayedComponents: .date) {
                        Text("Starts", comment: "Event editor: the start of the event")
                    }
                    DatePicker(selection: lastDay, in: firstDayBound..., displayedComponents: .date) {
                        Text("Ends", comment: "Event editor: the end of the event")
                    }
                } else {
                    DatePicker(selection: start, displayedComponents: [.date, .hourAndMinute]) {
                        Text("Starts", comment: "Event editor: the start of the event")
                    }
                    DatePicker(selection: $draft.end, in: endBound..., displayedComponents: [.date, .hourAndMinute]) {
                        Text("Ends", comment: "Event editor: the end of the event")
                    }
                }
                ForEach(errors.time, id: \.self) { issue in
                    FormIssueText(issue: issue)
                }
            }
            .id(EventFormErrors.Place.time)
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $draft.memo, axis: .vertical) {
                        Text("Notes", comment: "Detail sheet row: the user's own note on an event")
                    }
                    .lineLimit(2...8)
                    if let issue = errors.memo {
                        FormIssueText(issue: issue)
                    }
                }
                .id(EventFormErrors.Place.memo)
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    ColorChoiceGrid(selection: $draft.color, standardFill: Token.blockEvent)
                    if let issue = errors.color {
                        FormIssueText(issue: issue)
                    }
                }
                .id(EventFormErrors.Place.color)
            } header: {
                Text("Color", comment: "Class editor: header over the color circles")
            }
            if isEditing {
                Section {
                    Button(role: .destructive, action: onDelete) {
                        Text(
                            "Delete event",
                            comment: "Event editor: the button that deletes the event, and its confirmation")
                    }
                    .accessibilityIdentifier("event.delete")
                }
            }
        }
        .environment(\.timeZone, timeZone)
    }

    // MARK: - What the pickers hold

    private var allDay: Binding<Bool> {
        Binding {
            draft.isAllDay
        } set: { on in
            draft.setAllDay(on, timeZone: timeZone)
        }
    }

    /// Moving the start takes the end along: the event stays as long as it was.
    private var start: Binding<Date> {
        Binding {
            draft.start
        } set: { date in
            draft.moveStart(to: date)
        }
    }

    /// An end comes at least a minute after the start.
    private var endBound: Date {
        draft.start.addingTimeInterval(60)
    }

    /// A day of the draft as a date picker holds it: the start of that day on this device, and back.
    private var firstDay: Binding<Date> {
        Binding {
            draft.firstDay.startOfDay(in: timeZone)
        } set: { date in
            draft.moveFirstDay(to: LocalDate(date, in: timeZone))
        }
    }

    private var lastDay: Binding<Date> {
        Binding {
            draft.lastDay.startOfDay(in: timeZone)
        } set: { date in
            draft.lastDay = LocalDate(date, in: timeZone)
        }
    }

    private var firstDayBound: Date {
        draft.firstDay.startOfDay(in: timeZone)
    }
}
