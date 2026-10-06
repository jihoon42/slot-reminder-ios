import SwiftUI

/// The rest of an evaluation under the sheet's summary (docs/app-ios.md §4): the team, the other side — the team's
/// members when the user evaluates, the evaluator when the user is evaluated, "Hidden" while 42 does not name one —
/// the status, what it overlaps, and the project's page on the intra.
///
/// The logins are what 42 told this user about their own evaluation. They are shown on this screen and used for
/// nothing else: not logged, not part of any error message, not collected anywhere.
struct EvaluationDetailView: View {
    let evaluation: Evaluation
    var timeZone: TimeZone = .current

    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            if let team = evaluation.team.name, !team.isEmpty {
                LabeledContent {
                    Text(verbatim: team)
                } label: {
                    Text("Team", comment: "Evaluation detail row: the name of the team being evaluated")
                }
            }
            switch evaluation.role {
            case .corrector:
                if !evaluation.correctedLogins.isEmpty {
                    LabeledContent {
                        Text(
                            verbatim: evaluation.correctedLogins.formatted(
                                .list(type: .and, width: .narrow).locale(locale)))
                    } label: {
                        Text("Members", comment: "Evaluation detail row: the logins of the team the user evaluates")
                    }
                }
            case .corrected:
                LabeledContent {
                    if let login = evaluation.correctorLogin {
                        Text(verbatim: login)
                    } else {
                        Text(
                            "Hidden",
                            comment:
                                "Evaluation detail: shown in place of the evaluator's login while 42 keeps it hidden"
                        )
                    }
                } label: {
                    Text(verbatim: Evaluation.Role.corrector.localizedName)
                }
            }
            LabeledContent {
                Text(verbatim: DetailText.statusName(evaluation.status))
            } label: {
                Text("Status", comment: "Evaluation detail row: scheduled, completed or cancelled")
            }
        }
        DetailConflictsSection(conflicts: evaluation.conflicts, timeZone: timeZone)
        if let project = evaluation.project, let url = IntraLinks.project(slug: project.slug) {
            Section {
                IntraLinkRow(
                    url: url,
                    title: Text(
                        "Open project on Intra",
                        comment: "Evaluation detail: opens the project's page on the 42 intra in the browser"))
            }
        }
    }
}
