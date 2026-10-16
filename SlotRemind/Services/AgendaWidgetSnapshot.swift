import Foundation

extension WidgetSnapshot {
    /// The snapshot of the agenda on hand at `now` (docs/app-ios.md §4 "위젯"): the scheduled evaluations that
    /// have not ended, by start and at most `evaluationLimit`; the open slot windows that have not ended and begin
    /// within `slotHorizon`, by start. Windows go in whole — the widget cuts a window under way to what remains
    /// of it at the moment it draws, as the app does.
    init(items: [AgendaItem], now: Date) {
        var evaluations: [Evaluation] = []
        var slotWindows: [SlotWindow] = []
        let horizon = now.addingTimeInterval(Self.slotHorizon)
        for item in items {
            switch item {
            case .evaluation(let evaluation) where evaluation.status == .scheduled && evaluation.endAt > now:
                evaluations.append(Evaluation(evaluation))
            case .slotWindow(let window) where window.endAt > now && window.beginAt < horizon:
                slotWindows.append(SlotWindow(beginAt: window.beginAt, endAt: window.endAt))
            case .evaluation, .slotWindow, .classOccurrence, .event:
                break
            }
        }
        evaluations.sort { lhs, rhs in
            lhs.beginAt != rhs.beginAt ? lhs.beginAt < rhs.beginAt : lhs.id < rhs.id
        }
        slotWindows.sort { lhs, rhs in
            lhs.beginAt != rhs.beginAt ? lhs.beginAt < rhs.beginAt : lhs.endAt < rhs.endAt
        }
        self.init(
            refreshedAt: now, evaluations: Array(evaluations.prefix(Self.evaluationLimit)), slotWindows: slotWindows)
    }
}

extension WidgetSnapshot.Evaluation {
    /// The module's `Evaluation` is named in full: inside this extension the bare name is this type.
    init(_ evaluation: SlotRemind.Evaluation) {
        self.init(
            id: evaluation.id, projectName: evaluation.project?.name, role: Role(evaluation.role),
            beginAt: evaluation.beginAt, endAt: evaluation.endAt, hasConflict: !evaluation.conflicts.isEmpty)
    }
}

extension WidgetSnapshot.Evaluation.Role {
    init(_ role: SlotRemind.Evaluation.Role) {
        switch role {
        case .corrector: self = .corrector
        case .corrected: self = .corrected
        }
    }
}
