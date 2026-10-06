import Foundation

/// How agenda items are named wherever they are shown — the grid, the Upcoming list, the detail sheet — so the
/// three never drift apart.
extension AgendaItem.Kind {
    /// The SF Symbol of docs/design.md §4.4.
    var symbolName: String {
        switch self {
        case .evaluation: "person.2"
        case .slotWindow: "clock"
        case .classOccurrence: "book"
        case .event: "calendar.badge.clock"
        }
    }
}

extension ConflictRef.Kind {
    /// The symbol of the class or event an item overlaps: the same as on that item itself.
    var symbolName: String {
        switch self {
        case .classOccurrence: AgendaItem.Kind.classOccurrence.symbolName
        case .event: AgendaItem.Kind.event.symbolName
        }
    }
}

extension AgendaItem {
    /// What the item is called: the project of an evaluation ("Evaluation" until the server knows it), "Open slot"
    /// for a slot window, the user's own title for a class or event.
    var displayTitle: String {
        switch self {
        case .evaluation(let evaluation):
            evaluation.project?.name
                ?? String(
                    localized: "Evaluation",
                    comment: "Upcoming row title when the evaluation's project is not known yet")
        case .slotWindow:
            String(
                localized: "Open slot",
                comment: "Upcoming row title and grid label for an open, unbooked slot window")
        case .event(let event):
            event.title
        case .classOccurrence(let occurrence):
            occurrence.title
        }
    }
}

extension Evaluation.Role {
    /// The whole word, for lists, the detail sheet and VoiceOver.
    var localizedName: String {
        switch self {
        case .corrector:
            String(localized: "Evaluator", comment: "Upcoming row detail: the user evaluates someone (role corrector)")
        case .corrected:
            String(
                localized: "Being evaluated",
                comment: "Upcoming row detail: the user is being evaluated (role corrected)")
        }
    }

    /// What fits on the second line of a grid block, about 42 pt wide (docs/design.md §5.2).
    var abbreviation: String {
        switch self {
        case .corrector:
            String(
                localized: "Eval",
                comment:
                    "Grid block, second line: the user evaluates someone (role corrector). An abbreviation of at most 7 Latin letters"
            )
        case .corrected:
            String(
                localized: "Def",
                comment:
                    "Grid block, second line: the user is being evaluated, defending a project (role corrected). An abbreviation of at most 7 Latin letters"
            )
        }
    }
}
