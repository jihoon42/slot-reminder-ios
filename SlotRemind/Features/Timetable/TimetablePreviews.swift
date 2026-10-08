#if DEBUG
    import SwiftUI

    /// The Timetable tab in the states of docs/design.md §6, each light and dark: the list empty, with its
    /// sections, loading and failed; a set's screen; the class editor new, editing, and with a 409 and a 400 said
    /// where they belong. The sets are `SampleTimetables` as of the Week previews' fixed "now".
    private enum TimetableSample {
        static let now = SampleAgenda.previewNow(in: .current)
        static let today = LocalDate(now, in: .current)

        static var sets: [Timetable] {
            (try? SampleTimetables.sets(now: now, originHour: 9, timeZone: .current).map(Timetable.init)) ?? []
        }

        static var current: Timetable {
            sets.first { $0.id == SampleTimetables.currentSetID } ?? sets[0]
        }

        /// Algorithms with a second time that lands on Networks: what a 409 comes back for.
        static var overlapping: TimetableItemDraft {
            var draft = TimetableItemDraft(current.items[1])
            draft.addCell()
            return draft
        }
    }

    private struct ListPreview: View {
        let sets: [Timetable]
        var loadState = TimetableStore.LoadState.loaded

        var body: some View {
            NavigationStack {
                TimetableListContent(
                    sections: TimetableSections.make(sets: sets, today: TimetableSample.today), loadState: loadState
                )
                .navigationTitle(Text("Timetable", comment: "Tab title: weekly class timetables"))
            }
        }
    }

    private struct SetPreview: View {
        let timetable: Timetable

        var body: some View {
            NavigationStack {
                TimetableSetContent(timetable: timetable)
                    .navigationTitle(Text(verbatim: timetable.name))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    private struct EditorPreview: View {
        @State var draft: TimetableItemDraft
        var errors = ItemFormErrors()
        var isEditing = false

        var body: some View {
            NavigationStack {
                TimetableItemForm(draft: $draft, errors: errors, isEditing: isEditing)
                    .navigationTitle(Text(verbatim: isEditing ? "Edit weekly event" : "New weekly event"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    private struct SetEditorPreview: View {
        @State var draft = TimetableSetDraft(newFrom: TimetableSample.today)
        var errors = SetFormErrors()

        var body: some View {
            NavigationStack {
                TimetableSetForm(draft: $draft, errors: errors)
                    .navigationTitle(Text(verbatim: "New timetable"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    // MARK: - The list

    #Preview("Timetable · sections") {
        ListPreview(sets: TimetableSample.sets)
    }

    #Preview("Timetable · sections · dark") {
        ListPreview(sets: TimetableSample.sets).preferredColorScheme(.dark)
    }

    #Preview("Timetable · empty") {
        ListPreview(sets: [])
    }

    #Preview("Timetable · empty · dark") {
        ListPreview(sets: []).preferredColorScheme(.dark)
    }

    #Preview("Timetable · loading") {
        ListPreview(sets: [], loadState: .loading)
    }

    #Preview("Timetable · loading · dark") {
        ListPreview(sets: [], loadState: .loading).preferredColorScheme(.dark)
    }

    #Preview("Timetable · could not load") {
        ListPreview(sets: [], loadState: .failed(.network))
    }

    #Preview("Timetable · could not load · dark") {
        ListPreview(sets: [], loadState: .failed(.network)).preferredColorScheme(.dark)
    }

    #Preview("Timetable · reload failed over the list") {
        ListPreview(sets: TimetableSample.sets, loadState: .failed(.serverError))
    }

    // MARK: - A set

    #Preview("Set · classes") {
        SetPreview(timetable: TimetableSample.current)
    }

    #Preview("Set · classes · dark") {
        SetPreview(timetable: TimetableSample.current).preferredColorScheme(.dark)
    }

    #Preview("Set · no classes") {
        SetPreview(timetable: TimetableSample.current.with(items: []))
    }

    #Preview("Set · sheet") {
        SetEditorPreview()
    }

    #Preview("Set · sheet · name missing") {
        SetEditorPreview(errors: TimetableSetDraft(newFrom: TimetableSample.today).localErrors)
    }

    // MARK: - The class editor

    #Preview("Class · new") {
        EditorPreview(draft: TimetableItemDraft(newIn: TimetableSample.current))
    }

    #Preview("Class · new · dark") {
        EditorPreview(draft: TimetableItemDraft(newIn: TimetableSample.current)).preferredColorScheme(.dark)
    }

    #Preview("Class · editing") {
        EditorPreview(draft: TimetableItemDraft(TimetableSample.current.items[0]), isEditing: true)
    }

    #Preview("Class · editing · dark") {
        EditorPreview(draft: TimetableItemDraft(TimetableSample.current.items[0]), isEditing: true)
            .preferredColorScheme(.dark)
    }

    #Preview("Class · 409 under the cell") {
        let draft = TimetableSample.overlapping
        EditorPreview(
            draft: draft, errors: ItemFormErrors(.overlap(draft.cells[1].time), sent: draft), isEditing: true)
    }

    #Preview("Class · 409 under the cell · dark") {
        let draft = TimetableSample.overlapping
        EditorPreview(
            draft: draft, errors: ItemFormErrors(.overlap(draft.cells[1].time), sent: draft), isEditing: true
        )
        .preferredColorScheme(.dark)
    }

    #Preview("Class · 400 under the fields") {
        let draft = TimetableSample.overlapping
        EditorPreview(
            draft: draft,
            errors: ItemFormErrors(
                .validation(["title": "x", "times[0].location": "y", "times[1]": "z"]), sent: draft),
            isEditing: true)
    }

    #Preview("Class · 400 under the fields · dark") {
        let draft = TimetableSample.overlapping
        EditorPreview(
            draft: draft,
            errors: ItemFormErrors(
                .validation(["title": "x", "times[0].location": "y", "times[1]": "z"]), sent: draft),
            isEditing: true
        )
        .preferredColorScheme(.dark)
    }

    #Preview("Class · could not reach the server") {
        let draft = TimetableSample.overlapping
        EditorPreview(draft: draft, errors: ItemFormErrors(.network, sent: draft), isEditing: true)
    }
#endif
