import SwiftUI
import WidgetKit

/// The small widget's face (design.md §4.2, §6): a header of symbol and label, a `headline` title and a `caption`
/// line — system text styles and the tokens, nothing else; spacing in multiples of four (design.md §4.3).
struct SlotRemindWidgetView: View {
    let state: WidgetState
    /// The moment the entry is for: what "within the week" is measured from.
    let now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            Spacer(minLength: 0)
            title
                .font(.headline)
                .lineLimit(2)
            subtitle
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(WidgetLink.url(for: state, timeZone: .current))
        .accessibilityElement(children: .combine)
    }

    // MARK: - The three states

    private var header: some View {
        HStack(spacing: 4) {
            Image(systemName: symbolName)
                .foregroundStyle(symbolColor)
                .widgetAccentable()
            label
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }

    /// design.md §4.4: the evaluation's and the slot window's symbols, and one for the signed-out state.
    private var symbolName: String {
        switch state {
        case .signedOut: "person.crop.circle.badge.exclamationmark"
        case .evaluation: "person.2"
        case .openSlots: "clock"
        }
    }

    /// 42 items in the accent colour, as in the app; the signed-out state has nothing of 42 to show.
    private var symbolColor: Color {
        switch state {
        case .signedOut: .secondary
        case .evaluation, .openSlots: Token.accent
        }
    }

    @ViewBuilder private var label: some View {
        switch state {
        case .signedOut:
            Text("Not signed in", comment: "Widget header when nobody is signed in")
        case .evaluation:
            Text("Next evaluation", comment: "Widget gallery name; widget header over the next evaluation")
        case .openSlots:
            Text("No evaluation", comment: "Widget header when no evaluation is booked: the open slots follow")
        }
    }

    @ViewBuilder private var title: some View {
        switch state {
        case .signedOut:
            Text("Sign in", comment: "Widget title when nobody is signed in")
        case .evaluation(let evaluation, _):
            if let name = evaluation.projectName {
                Text(verbatim: name)
            } else {
                Text("Evaluation", comment: "Widget title for an evaluation whose project is not known yet")
            }
        case .openSlots(let count, _) where count > 0:
            Text(
                "\(count) open slots",
                comment: "Widget title when no evaluation is booked: how many open slot windows the next two days hold"
            )
        case .openSlots:
            Text(
                "All clear",
                comment: "Widget title when no evaluation is booked and no slot is open: the reassuring state")
        }
    }

    @ViewBuilder private var subtitle: some View {
        switch state {
        case .signedOut:
            Text("Open the app to sign in.", comment: "Widget caption when nobody is signed in")
        case .evaluation(let evaluation, let isUnderWay):
            HStack(spacing: 4) {
                Text(
                    "\(when(evaluation, isUnderWay: isUnderWay)) · \(roleName(evaluation.role))",
                    comment: "Two things on one line, apart: when the evaluation begins · the user's role")
                if evaluation.hasConflict {
                    Image(systemName: "exclamationmark.triangle")
                        .foregroundStyle(Token.conflictBadge)
                        .accessibilityLabel(
                            Text("Conflict", comment: "VoiceOver, widget: the evaluation overlaps an event"))
                }
            }
        case .openSlots(_, let window?):
            Text(verbatim: WidgetText.range(of: window, timeZone: .current, locale: locale))
        case .openSlots:
            Text(
                "No open slots in the next two days",
                comment: "Widget caption under All clear: the span the widget looks at")
        }
    }

    // MARK: - Words

    /// "Now" once the evaluation has begun, otherwise when it does (`WidgetText.time`).
    private func when(_ evaluation: WidgetSnapshot.Evaluation, isUnderWay: Bool) -> String {
        if isUnderWay {
            return String(localized: "Now", comment: "Widget: the evaluation has begun")
        }
        return WidgetText.time(of: evaluation, now: now, timeZone: .current, locale: locale)
    }

    /// The grid's abbreviations (design.md §5.2): the caption has no room for the whole word beside the time.
    private func roleName(_ role: WidgetSnapshot.Evaluation.Role) -> String {
        switch role {
        case .corrector:
            String(
                localized: "Eval",
                comment: "Widget caption: the user evaluates someone (role corrector). The grid's abbreviation")
        case .corrected:
            String(
                localized: "Def",
                comment: "Widget caption: the user is being evaluated (role corrected). The grid's abbreviation")
        }
    }
}
