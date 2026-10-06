import SwiftUI

/// One cell of a class in the editor (docs/app-ios.md §4), as two rows of the form: the day of the week with the
/// start and the end, in quarter hours, and under it where it takes place. What is wrong with the cell is said
/// under the location, and the cell is removed by swiping either row — unless it is the class's only one.
struct CellEditor: View {
    @Binding var cell: TimetableItemDraft.Cell
    /// What is said under the cell.
    var issues: [FormIssue] = []
    /// nil when the cell cannot be removed: a class keeps one.
    var onDelete: (() -> Void)?

    @Environment(\.locale) private var locale

    var body: some View {
        Group {
            timeRow
                // The two rows are one cell: no line between them.
                .listRowSeparator(.hidden, edges: .bottom)
            placeRow
        }
        .swipeActions(edge: .trailing) {
            if let onDelete {
                Button(role: .destructive, action: onDelete) {
                    Label {
                        Text("Delete", comment: "Class editor: swipe action that removes a time")
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
    }

    /// The day, then the start and the end: on one line where they fit, the times under the day where they do not
    /// (the largest text sizes). VoiceOver reads the row as the cell — "Monday, 9:00 – 10:30 AM" — and then its
    /// three controls.
    private var timeRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                dayMenu
                Spacer(minLength: 8)
                times
            }
            VStack(alignment: .leading, spacing: 8) {
                dayMenu
                times
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: TimetableText.cellDescription(cell.time, locale: locale)))
    }

    private var times: some View {
        HStack(spacing: 8) {
            QuarterHourPicker(minute: $cell.time.startMinute, identifier: "timetable.cell.\(cell.id).start")
            Text(verbatim: "–")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            QuarterHourPicker(minute: $cell.time.endMinute, isEnd: true, identifier: "timetable.cell.\(cell.id).end")
        }
        // Never narrower than its two pickers and the dash: offered less by the row, a stack gives up the dash.
        .fixedSize()
    }

    /// The days from Monday, by the names the locale's calendar gives them. Closed, the menu shows the short name:
    /// the full one and two time pickers do not fit a 375 pt row.
    private var dayMenu: some View {
        Menu {
            Picker(selection: $cell.time.weekday) {
                ForEach(1...7, id: \.self) { weekday in
                    Text(verbatim: TimetableText.weekdayName(weekday, locale: locale)).tag(weekday)
                }
            } label: {
                Text("Day", comment: "Class editor: the menu that picks the day of the week of a time")
            }
        } label: {
            HStack(spacing: 4) {
                Text(verbatim: TimetableText.shortWeekdayName(cell.time.weekday, locale: locale))
                Image(systemName: "chevron.up.chevron.down")
                    .imageScale(.small)
            }
        }
        .accessibilityLabel(Text("Day", comment: "Class editor: the menu that picks the day of the week of a time"))
        .accessibilityValue(Text(verbatim: TimetableText.weekdayName(cell.time.weekday, locale: locale)))
        .accessibilityIdentifier("timetable.cell.\(cell.id).day")
    }

    private var placeRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField(text: $cell.location) {
                Text("Location", comment: "Detail sheet row: where a class or event takes place")
            }
            .accessibilityIdentifier("timetable.cell.\(cell.id).location")
            ForEach(issues, id: \.self) { issue in
                FormIssueText(issue: issue)
            }
        }
        .id(ItemFormErrors.Place.cell(cell.id))
    }
}

/// One line that says what is wrong, under the field or the cell it is about, or over the form.
struct FormIssueText: View {
    let issue: FormIssue

    var body: some View {
        Text(verbatim: issue.message)
            .font(.footnote)
            .foregroundStyle(.red)
            .accessibilityIdentifier("timetable.issue")
    }
}
