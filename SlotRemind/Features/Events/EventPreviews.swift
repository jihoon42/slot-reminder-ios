#if DEBUG
    import SwiftUI

    /// The event editor in the states of docs/design.md §6, each light and dark: a new event, one being changed,
    /// an all-day one, a 400 said under its fields, and the server out of reach. The events are the sample week's,
    /// as of the Week previews' fixed "now".
    private enum EventSample {
        static let now = SampleAgenda.previewNow(in: .current)

        static var events: [PersonalEvent] {
            let zone = TimeZone.current
            let weekStart = TimeRules.weekStart(containing: now, in: zone)
            return SampleAgenda.items(weekStart: weekStart, timeZone: zone).compactMap { item in
                if case .event(let event) = item { return event }
                return nil
            }
        }

        /// The dentist appointment: a timed event with a colour and a note.
        static var dentist: PersonalEvent? { events.first { $0.memo != nil } }
        /// The hackathon: an all-day event over two days.
        static var hackathon: PersonalEvent? { events.first { $0.isAllDay && $0.color != nil } }

        /// A new event on Wednesday at 14:00.
        static var newDraft: EventDraft {
            EventDraft(newFrom: now.addingTimeInterval(220 * 60), timeZone: .current)
        }

        static func draft(_ event: PersonalEvent?) -> EventDraft {
            event.map { EventDraft($0, timeZone: .current, allDayZone: .current) } ?? newDraft
        }
    }

    private struct EditorPreview: View {
        @State var draft: EventDraft
        var errors = EventFormErrors()
        var isEditing = false

        var body: some View {
            NavigationStack {
                EventForm(draft: $draft, errors: errors, isEditing: isEditing)
                    .navigationTitle(Text(verbatim: isEditing ? "Edit event" : "New event"))
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    #Preview("Event · new") {
        EditorPreview(draft: EventSample.newDraft)
    }

    #Preview("Event · new · dark") {
        EditorPreview(draft: EventSample.newDraft).preferredColorScheme(.dark)
    }

    #Preview("Event · editing") {
        EditorPreview(draft: EventSample.draft(EventSample.dentist), isEditing: true)
    }

    #Preview("Event · editing · dark") {
        EditorPreview(draft: EventSample.draft(EventSample.dentist), isEditing: true).preferredColorScheme(.dark)
    }

    #Preview("Event · all-day") {
        EditorPreview(draft: EventSample.draft(EventSample.hackathon), isEditing: true)
    }

    #Preview("Event · all-day · dark") {
        EditorPreview(draft: EventSample.draft(EventSample.hackathon), isEditing: true).preferredColorScheme(.dark)
    }

    #Preview("Event · 400 under the fields") {
        EditorPreview(
            draft: EventSample.draft(EventSample.dentist),
            errors: EventFormErrors(.validation(["title": "x", "ends_at": "y", "location": "z"])), isEditing: true)
    }

    #Preview("Event · 400 under the fields · dark") {
        EditorPreview(
            draft: EventSample.draft(EventSample.dentist),
            errors: EventFormErrors(.validation(["title": "x", "ends_at": "y", "location": "z"])), isEditing: true
        )
        .preferredColorScheme(.dark)
    }

    #Preview("Event · all-day refused") {
        EditorPreview(
            draft: EventSample.draft(EventSample.hackathon), errors: EventFormErrors(.validation(["all_day": "x"])),
            isEditing: true)
    }

    #Preview("Event · could not reach the server") {
        EditorPreview(draft: EventSample.draft(EventSample.dentist), errors: EventFormErrors(.network), isEditing: true)
    }

    #Preview("Event · could not reach the server · dark") {
        EditorPreview(draft: EventSample.draft(EventSample.dentist), errors: EventFormErrors(.network), isEditing: true)
            .preferredColorScheme(.dark)
    }
#endif
