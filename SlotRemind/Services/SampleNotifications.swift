#if DEBUG
    import APIClient
    import Foundation
    import OpenAPIRuntime

    /// The notification history behind `-uiTesting`, the previews and the tests (docs/app-ios.md §9): forty-five
    /// notifications of every kind and status — the three exam kinds of 1.1 among them — newest first, hung on the
    /// moment the server was started so that the pages stay put. The texts are what the server would have rendered
    /// in English; the ids count down.
    enum SampleNotifications {
        typealias Notification = Components.Schemas.Notification

        static let count = 45
        /// Five hours between notifications: nine days of history, so the list has day sections and two pages.
        static let spacing: TimeInterval = 5 * 3600
        /// The newest notification is three hours ahead: a reminder that is still pending.
        static let lead: TimeInterval = 3 * 3600
        static let firstID: Int64 = 9000

        /// The evaluations the notifications point at: one in the agenda the app has loaded, one it has to ask the
        /// server for.
        struct EvaluationIDs: Equatable, Sendable {
            let cached: Int64
            let fetched: Int64
        }

        /// The kinds in the order they repeat.
        static let kinds: [Notification.kindPayload] = [
            .eval_reminder, .slot_reminder, .eval_created, .conflict, .eval_rescheduled, .daily_digest,
            .eval_cancelled, .intra_token_invalid, .exam_reminder, .exam_conflict, .exam_slot_open,
        ]

        /// `listNotifications` for `limit` and `offset`: the page, and the offset of the next one while there is
        /// one. `limit` is clamped to the server's bounds.
        static func page(
            now: Date, limit: Int?, offset: Int?, evaluationIDs: EvaluationIDs, examID: Int64
        ) -> Components.Schemas.NotificationPage {
            let limit = min(max(limit ?? 30, 1), 100)
            let offset = max(offset ?? 0, 0)
            let all = notifications(now: now, evaluationIDs: evaluationIDs, examID: examID)
            let items = Array(all.dropFirst(offset).prefix(limit))
            let next = offset + limit
            return .init(items: items, next_offset: next < all.count ? next : nil)
        }

        /// Every notification, newest first. `examID` is the exam the exam kinds point at.
        static func notifications(now: Date, evaluationIDs: EvaluationIDs, examID: Int64) -> [Notification] {
            (0..<count).map { index in
                notification(index, now: now, evaluationIDs: evaluationIDs, examID: examID)
            }
        }

        private static func notification(
            _ index: Int, now: Date, evaluationIDs: EvaluationIDs, examID: Int64
        ) -> Notification {
            let kind = kinds[index % kinds.count]
            let scheduledFor = now.addingTimeInterval(lead - TimeInterval(index) * spacing)
            let status: Notification.statusPayload
            switch index {
            case 0: status = .pending
            case 4, 20: status = .failed
            case 9, 14, 30: status = .cancelled
            default: status = .sent
            }
            // The evaluation ids alternate every cycle of kinds: the first cycle's are in the loaded agenda.
            let evaluationID = (index / kinds.count).isMultiple(of: 2) ? evaluationIDs.cached : evaluationIDs.fetched
            let text = text(for: kind)
            return Notification(
                id: firstID - Int64(index), kind: kind, title: text.title, body: text.body,
                data: data(for: kind, scheduledFor: scheduledFor, evaluationID: evaluationID, examID: examID),
                status: status,
                scheduled_for: scheduledFor, sent_at: status == .sent ? scheduledFor.addingTimeInterval(3) : nil,
                created_at: scheduledFor.addingTimeInterval(-86_400))
        }

        /// What the server renders for each kind (`i18n`), in English.
        static func text(for kind: Notification.kindPayload) -> (title: String, body: String) {
            switch kind {
            case .eval_reminder:
                ("Evaluation in 15 minutes", "Philosophers · you evaluate student2's group.")
            case .slot_reminder:
                ("Open slot in 30 minutes", "Your slot has not been booked yet.")
            case .eval_created:
                ("New evaluation booked", "minishell · student3 evaluates your group on Thursday.")
            case .conflict:
                ("Evaluation overlaps a class", "Philosophers overlaps Operating systems on Monday.")
            case .eval_rescheduled:
                ("Evaluation moved", "minishell now starts 45 minutes later on Thursday.")
            case .daily_digest:
                ("Today", "1 evaluation and 2 open slots. The first is at 10:00.")
            case .eval_cancelled:
                ("Evaluation cancelled", "Philosophers on Monday was cancelled by the other team.")
            case .intra_token_invalid:
                ("Your 42 login expired", "Sign in again to keep your evaluations and slots in sync.")
            case .exam_reminder:
                ("Exam in 1 day", "Tomorrow 15:00 · Exam Rank 02 · Cluster 3")
            case .exam_conflict:
                ("Exam overlaps an event", "Tomorrow 15:00 Exam Rank 02 overlaps: Operating systems")
            case .exam_slot_open:
                (
                    "Open slot during your exam",
                    "You have a slot open during Exam Rank 02 at tomorrow 15:00 (15 min from 16:00). Close it now, or you will have to cancel the evaluation."
                )
            }
        }

        /// The deep-link payload of each kind (`notify/plan.go`).
        private static func data(
            for kind: Notification.kindPayload, scheduledFor: Date, evaluationID: Int64, examID: Int64
        ) -> Notification.dataPayload? {
            let values: [String: (any Sendable)?]
            switch kind {
            case .eval_reminder, .eval_created, .conflict, .eval_rescheduled, .eval_cancelled:
                // The container validates its values: a plain `Int`, as JSON has no wider number.
                values = ["evaluation_id": Int(evaluationID)]
            case .slot_reminder:
                let begin = scheduledFor.addingTimeInterval(30 * 60)
                values = [
                    "window_begin": begin.formatted(.iso8601),
                    "window_end": begin.addingTimeInterval(3600).formatted(.iso8601),
                ]
            case .daily_digest:
                values = ["date": scheduledFor.formatted(.iso8601.year().month().day())]
            case .intra_token_invalid:
                values = ["action": "login"]
            case .exam_reminder, .exam_conflict:
                values = ["exam_id": Int(examID)]
            case .exam_slot_open:
                let begin = scheduledFor.addingTimeInterval(60 * 60)
                values = [
                    "exam_id": Int(examID), "window_begin": begin.formatted(.iso8601),
                    "window_end": begin.addingTimeInterval(15 * 60).formatted(.iso8601),
                ]
            }
            guard let container = try? OpenAPIRuntime.OpenAPIObjectContainer(unvalidatedValue: values) else {
                return nil
            }
            return .init(additionalProperties: container)
        }
    }
#endif
