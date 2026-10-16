import SwiftUI

/// What a row of the Home tab's exams, or an exam notification, opens (docs/app-ios.md §4 "Home"): the same shape
/// as the agenda's detail sheet — a summary drawn over a system list — with where the exam is, the slot windows
/// the user has open during it (a slot booked then leaves an evaluation to cancel), what it overlaps, and the
/// intra's slots page. Exams are 42's and cannot be changed here.
struct ExamDetailSheet: View {
    let exam: Exam
    /// The display zone of the list the exam was picked from.
    var timeZone: TimeZone = .current

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale

    var body: some View {
        NavigationStack {
            List {
                Section {
                    DetailSummary(
                        symbol: Exam.symbolName, tint: Token.accent, title: exam.name,
                        timeRange: DetailText.timeRange(
                            from: exam.beginAt, to: exam.endAt, timeZone: timeZone, locale: locale),
                        length: Text(
                            verbatim: DetailText.length(from: exam.beginAt, to: exam.endAt, locale: locale)),
                        conflictCount: exam.conflicts.count, identifier: "exam.summary"
                    )
                    .listRowBackground(Color.clear)
                }
                ExamDetailView(exam: exam, timeZone: timeZone)
            }
            .contentMargins(.top, 8, for: .scrollContent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Done", comment: "Detail sheet: close it")
                    }
                    .accessibilityIdentifier("exam.done")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

/// The rest of an exam under the sheet's summary: its place, the slots left open during it with a line on what
/// that means, what it overlaps, and the intra's slots page.
struct ExamDetailView: View {
    let exam: Exam
    var timeZone: TimeZone = .current

    @Environment(\.locale) private var locale

    var body: some View {
        if let location = exam.location {
            Section {
                LabeledContent {
                    Text(verbatim: location)
                } label: {
                    Text("Location", comment: "Detail sheet row: where a class or event takes place")
                }
            }
        }
        if !exam.openSlotWindows.isEmpty {
            Section {
                ForEach(Array(exam.openSlotWindows.enumerated()), id: \.offset) { _, window in
                    Label {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(
                                verbatim: DetailText.timeRange(
                                    from: window.beginAt, to: window.endAt, timeZone: timeZone, locale: locale))
                            Text(verbatim: DetailText.chunks(window.chunkCount, locale: locale))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: Exam.openSlotSymbolName)
                            .foregroundStyle(Token.conflictBadge)
                    }
                    // The row, not the header: a section header's label is its drawn text, uppercase on iOS 18.
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("exam.openSlot.\(Int(window.beginAt.timeIntervalSince1970))")
                }
            } header: {
                Text(
                    "Open slots during the exam",
                    comment: "Exam detail: header over the slot windows the user has open during the exam")
            } footer: {
                Text(
                    "A slot booked during your exam leaves you an evaluation to cancel. Close these slots on the Intra.",
                    comment: "Exam detail: why an open slot during the exam is a problem, and what to do")
            }
        }
        DetailConflictsSection(conflicts: exam.conflicts, timeZone: timeZone)
        if let url = IntraLinks.slots {
            Section {
                IntraLinkRow(
                    url: url,
                    title: Text(
                        "Open slots page on Intra",
                        comment: "Slot window detail: opens the slots page of the 42 intra in the browser"))
            }
        }
    }
}
