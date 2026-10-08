import SwiftUI

/// The sheet that writes a timetable set (docs/app-ios.md §4): its name and the first and last day it applies on.
/// A new set runs from today for four months; an existing one can also be deleted from here, with its classes,
/// after a confirmation that says how many those are.
struct TimetableSetEditor: View {
    /// nil for a new set.
    let timetable: Timetable?
    /// Called with what the server stored, before the sheet closes.
    var onSaved: (Timetable) -> Void = { _ in }

    @Environment(SessionStore.self) private var session
    @Environment(TimetableStore.self) private var timetables
    @Environment(\.dismiss) private var dismiss

    @State private var draft: TimetableSetDraft
    @State private var errors = SetFormErrors()
    @State private var isBusy = false
    @State private var isConfirmingDelete = false

    init(timetable: Timetable?, onSaved: @escaping (Timetable) -> Void = { _ in }) {
        self.timetable = timetable
        self.onSaved = onSaved
        let draft = timetable.map(TimetableSetDraft.init) ?? TimetableSetDraft(newFrom: LocalDate(Date(), in: .current))
        _draft = State(initialValue: draft)
    }

    var body: some View {
        NavigationStack {
            TimetableSetForm(
                draft: $draft, errors: errors, isEditing: timetable != nil, onDelete: { isConfirmingDelete = true }
            )
            .disabled(isBusy)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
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
                        .accessibilityIdentifier("timetable.set.save")
                    }
                }
            }
            .confirmationDialog(
                Text("Delete this timetable?", comment: "Timetable sheet: asked before a timetable is deleted"),
                isPresented: $isConfirmingDelete, titleVisibility: .visible
            ) {
                Button(role: .destructive, action: delete) {
                    Text(
                        "Delete timetable",
                        comment: "Timetable sheet: the button that deletes the timetable, and its confirmation")
                }
            } message: {
                if let count = timetable?.items.count, count > 0 {
                    Text(
                        "\(count) weekly events will be deleted too.",
                        comment: "Timetable sheet, delete confirmation: how many weekly events the timetable has")
                }
            }
        }
        .interactiveDismissDisabled(isBusy)
        .onChange(of: draft) { old, new in
            errors = errors.remaining(after: old, changedTo: new)
        }
    }

    private var title: Text {
        if timetable == nil {
            Text("New timetable", comment: "Timetable sheet: title when it creates a timetable")
        } else {
            Text("Timetable details", comment: "Timetable sheet: title when it changes a timetable; also its button")
        }
    }

    private func save() {
        let localErrors = draft.localErrors
        guard localErrors.isEmpty else {
            errors = localErrors
            return
        }
        guard let user = session.state.user else { return }
        let input = draft.input
        isBusy = true
        Task {
            let result: Result<Timetable, APIFailure>
            if let timetable {
                result = await timetables.updateSet(id: timetable.id, input, user: user)
            } else {
                result = await timetables.createSet(input)
            }
            isBusy = false
            switch result {
            case .success(let saved):
                onSaved(saved)
                dismiss()
            case .failure(let failure):
                errors = SetFormErrors(failure)
            }
        }
    }

    private func delete() {
        guard let timetable, let user = session.state.user else { return }
        isBusy = true
        Task {
            let failure = await timetables.deleteSet(id: timetable.id, user: user)
            isBusy = false
            if let failure {
                errors = SetFormErrors(failure)
            } else {
                dismiss()
            }
        }
    }
}

/// The timetable sheet's form, as values: the name, the two days, and for an existing set the way to delete it.
struct TimetableSetForm: View {
    @Binding var draft: TimetableSetDraft
    var errors = SetFormErrors()
    var isEditing = false
    var onDelete: () -> Void = {}

    var body: some View {
        Form {
            if !errors.general.isEmpty {
                Section {
                    ForEach(errors.general, id: \.self) { issue in
                        FormIssueText(issue: issue)
                    }
                }
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    TextField(text: $draft.name) {
                        Text("Name", comment: "Timetable sheet: the field for the timetable's name")
                    }
                    .accessibilityIdentifier("timetable.set.name")
                    if let issue = errors.name {
                        FormIssueText(issue: issue)
                    }
                }
            }
            Section {
                DatePicker(selection: firstDay, displayedComponents: .date) {
                    Text("First day", comment: "Timetable sheet: the first day the timetable applies on")
                }
                DatePicker(
                    selection: lastDay, in: draft.validFrom.startOfDay(in: .current)..., displayedComponents: .date
                ) {
                    Text("Last day", comment: "Timetable sheet: the last day the timetable applies on")
                }
                if let issue = errors.period {
                    FormIssueText(issue: issue)
                }
            }
            if isEditing {
                Section {
                    Button(role: .destructive, action: onDelete) {
                        Text(
                            "Delete timetable",
                            comment: "Timetable sheet: the button that deletes the timetable, and its confirmation")
                    }
                }
            }
        }
        // A period ends on or after the day it starts: the last day follows a first day moved past it.
        .onChange(of: draft.validFrom) { _, first in
            if draft.validTo < first {
                draft.validTo = first
            }
        }
    }

    /// A day of the draft as a date picker holds it: the start of that day on this device, and back.
    private var firstDay: Binding<Date> {
        Binding {
            draft.validFrom.startOfDay(in: .current)
        } set: { date in
            draft.validFrom = LocalDate(date, in: .current)
        }
    }

    private var lastDay: Binding<Date> {
        Binding {
            draft.validTo.startOfDay(in: .current)
        } set: { date in
            draft.validTo = LocalDate(date, in: .current)
        }
    }
}
