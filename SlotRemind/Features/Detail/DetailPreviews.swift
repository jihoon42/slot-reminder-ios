#if DEBUG
    import SwiftUI

    /// The detail sheet in the states of docs/design.md §6, each with a light and a dark preview: the items are
    /// the sample week's, at the same fixed "now" as the Week previews. A class and an event carry "Edit", for
    /// which the sheet reads the stores; the `-uiTesting` ones stand in.
    private enum DetailExample {
        /// The user evaluates Philosophers in the middle of a class: an evaluation with a conflict.
        case evaluating
        /// The user's own project is evaluated by someone 42 does not name yet.
        case evaluated
        case slotWindow
        /// A slot window left open over a dentist appointment.
        case slotWindowInConflict
        /// A personal event with a note.
        case event
        case lesson

        func matches(_ item: AgendaItem) -> Bool {
            switch (self, item) {
            case (.evaluating, .evaluation(let evaluation)): evaluation.role == .corrector
            case (.evaluated, .evaluation(let evaluation)): evaluation.role == .corrected
            case (.slotWindow, .slotWindow(let window)): window.conflicts.isEmpty
            case (.slotWindowInConflict, .slotWindow(let window)): !window.conflicts.isEmpty
            case (.event, .event(let event)): event.memo != nil
            case (.lesson, .classOccurrence): true
            default: false
            }
        }
    }

    private struct DetailPreview: View {
        let example: DetailExample

        var body: some View {
            let zone = TimeZone.current
            let weekStart = TimeRules.weekStart(containing: SampleAgenda.previewNow(in: zone), in: zone)
            let items = SampleAgenda.items(weekStart: weekStart, timeZone: zone)
            if let item = items.first(where: example.matches) {
                ItemDetailSheet(item: item, timeZone: zone)
                    .environment(stores: AppDependencies.makeUITesting(options: UITestOptions(startsSignedIn: true)))
            } else {
                Text(verbatim: "The sample week has no such item.")
            }
        }
    }

    #Preview("Detail · evaluating, with a conflict") {
        DetailPreview(example: .evaluating)
    }

    #Preview("Detail · evaluating, with a conflict · dark") {
        DetailPreview(example: .evaluating).preferredColorScheme(.dark)
    }

    #Preview("Detail · being evaluated, evaluator hidden") {
        DetailPreview(example: .evaluated)
    }

    #Preview("Detail · being evaluated, evaluator hidden · dark") {
        DetailPreview(example: .evaluated).preferredColorScheme(.dark)
    }

    #Preview("Detail · slot window") {
        DetailPreview(example: .slotWindow)
    }

    #Preview("Detail · slot window · dark") {
        DetailPreview(example: .slotWindow).preferredColorScheme(.dark)
    }

    #Preview("Detail · slot window with a conflict") {
        DetailPreview(example: .slotWindowInConflict)
    }

    #Preview("Detail · slot window with a conflict · dark") {
        DetailPreview(example: .slotWindowInConflict).preferredColorScheme(.dark)
    }

    #Preview("Detail · event") {
        DetailPreview(example: .event)
    }

    #Preview("Detail · event · dark") {
        DetailPreview(example: .event).preferredColorScheme(.dark)
    }

    #Preview("Detail · class") {
        DetailPreview(example: .lesson)
    }

    #Preview("Detail · class · dark") {
        DetailPreview(example: .lesson).preferredColorScheme(.dark)
    }
#endif
