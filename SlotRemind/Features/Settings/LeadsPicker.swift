import SwiftUI

/// The leads of one reminder (docs/app-ios.md §4): how long before an evaluation, or an open slot, the notification
/// goes out. The presets are rows to check, any other number of minutes is typed in; the server takes ten at most,
/// between a minute and a week. Every change is handed back whole and saved by the Settings tab.
struct LeadsPicker: View {
    let title: Text
    /// What is on now, descending.
    let leads: [Int]
    var onChange: ([Int]) -> Void = { _ in }

    @Environment(\.locale) private var locale
    @State private var customText = ""
    @State private var inputIssue: LeadMinutes.InputIssue?

    var body: some View {
        List {
            Section {
                ForEach(LeadMinutes.presets, id: \.self) { preset in
                    let isOn = leads.contains(preset)
                    Button {
                        onChange(LeadMinutes.toggling(preset, in: leads))
                    } label: {
                        HStack {
                            Text(verbatim: SettingsText.leadName(preset, locale: locale))
                            Spacer()
                            if isOn {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(Token.accent)
                            }
                        }
                    }
                    .tint(.primary)
                    .disabled(!isOn && leads.count >= LeadMinutes.maxCount)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .accessibilityIdentifier("leads.preset.\(preset)")
                }
            } header: {
                Text("Before it begins", comment: "Reminder picker: header over the preset leads")
            } footer: {
                if leads.isEmpty {
                    Text(
                        "No reminder is sent while nothing is chosen.",
                        comment: "Reminder picker footer when no lead is on")
                }
            }
            Section {
                ForEach(LeadMinutes.custom(in: leads), id: \.self) { lead in
                    Text(verbatim: SettingsText.leadName(lead, locale: locale))
                        .accessibilityIdentifier("leads.custom.\(lead)")
                }
                .onDelete { offsets in
                    let custom = LeadMinutes.custom(in: leads)
                    let removed = Set(offsets.map { custom[$0] })
                    onChange(LeadMinutes.normalized(leads.filter { !removed.contains($0) }))
                }
                HStack {
                    TextField(text: $customText) {
                        Text("Minutes", comment: "Reminder picker: the field for a custom number of minutes")
                    }
                    .keyboardType(.numberPad)
                    .accessibilityIdentifier("leads.customField")
                    .onSubmit(add)
                    Button(action: add) {
                        Text("Add", comment: "Reminder picker: adds the typed number of minutes as a reminder")
                    }
                    .disabled(customText.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("leads.add")
                }
            } header: {
                Text("Custom", comment: "Reminder picker: header over the leads the user typed")
            } footer: {
                if let inputIssue {
                    Text(verbatim: SettingsText.inputIssueMessage(inputIssue))
                        .foregroundStyle(.red)
                        .accessibilityIdentifier("leads.issue")
                } else {
                    Text(
                        "Any number of minutes from 1 to 10,080 (a week), up to 10 reminders in all.",
                        comment: "Reminder picker footer: the server's bounds for a custom lead")
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: customText) {
            inputIssue = nil
        }
    }

    private func add() {
        switch LeadMinutes.parse(customText, addingTo: leads) {
        case .success(let minutes):
            onChange(LeadMinutes.normalized(leads + [minutes]))
            customText = ""
            inputIssue = nil
        case .failure(let issue):
            inputIssue = issue
        }
    }
}
