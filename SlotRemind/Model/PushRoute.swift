import APIClient
import Foundation

/// Where a notification leads when it is opened (docs/app-ios.md §5.3): read from a push payload — `kind` and the
/// deep-link `data` the server puts at the top level (`notify/apns.Payload`, `notify/plan.go`) — or from a row of
/// the history. Nothing here looks anything up; `Router.resolve` does, on the tab the route is for.
enum PushRoute: Equatable, Sendable {
    /// `evaluation_id`: the evaluation's detail sheet, found in the agenda or on the server, cancelled or not.
    case evaluation(id: Int64)
    /// `window_begin`/`window_end`: what remains of the open slot window overlapping that range, or just that time.
    case slotWindow(begin: Date, end: Date?)
    /// `exam_id` (1.1): the exam's detail sheet on the Home tab, found among the exams on hand or on the server.
    case exam(id: Int64)
    /// `date` of a daily digest: the week with that day, at the first scroll position.
    case day(LocalDate)
    /// The 42 login expired: sign in again, as from the paused-sync banner.
    case login
    /// A kind this app does not know, or a payload without what its kind needs: the Week tab and nothing more.
    case week

    /// The tab a route is taken on (docs/app-ios.md §4): exams live on the Home tab, everything else on the Week
    /// tab, which shows the agenda the rest is about.
    enum Destination: Equatable, Sendable {
        case home
        case week
    }

    var destination: Destination {
        switch self {
        case .exam: .home
        case .evaluation, .slotWindow, .day, .login, .week: .week
        }
    }
}

/// A push as the app delegate hands it on: what kind of notification it was, which one, and where it leads.
struct PushNotice: Equatable, Sendable {
    /// nil for a kind this app does not know.
    let kind: NotificationItem.Kind?
    let notificationID: Int64?
    let route: PushRoute

    init(kind: NotificationItem.Kind?, notificationID: Int64? = nil, route: PushRoute) {
        self.kind = kind
        self.notificationID = notificationID
        self.route = route
    }

    /// The payload of a notification, as `UNNotificationContent.userInfo` carries it. Numbers may come as any
    /// width, dates as RFC 3339 strings; whatever does not parse makes the route `.week`.
    init(userInfo: [AnyHashable: Any]) {
        let kind = (userInfo["kind"] as? String)
            .flatMap { Components.Schemas.Notification.kindPayload(rawValue: $0) }
            .map(NotificationItem.Kind.init)
        self.init(
            kind: kind, notificationID: JSONValues.integer(userInfo["notification_id"]).map(Int64.init),
            route: PushRoute(kind: kind, userInfo: userInfo))
    }

    /// Whether the agenda may have changed with this notification: a booking, a cancellation, a move, a
    /// reminder of something to be in the agenda, or a conflict with it — and a slot left open during an exam,
    /// which is a window of the agenda.
    var concernsAgenda: Bool {
        switch kind {
        case .evaluationCreated, .evaluationCancelled, .evaluationRescheduled, .evaluationReminder, .slotReminder,
            .conflict, .examSlotOpen:
            true
        case .dailyDigest, .intraTokenInvalid, .examReminder, .examConflict, nil:
            false
        }
    }

    /// Whether the exams on the Home tab may have changed with this notification (1.1).
    var concernsExams: Bool {
        switch kind {
        case .examReminder, .examConflict, .examSlotOpen:
            true
        case .evaluationCreated, .evaluationCancelled, .evaluationRescheduled, .evaluationReminder, .slotReminder,
            .conflict, .dailyDigest, .intraTokenInvalid, nil:
            false
        }
    }
}

extension PushRoute {
    /// The route of a payload of `kind` (docs/app-ios.md §5.3). A conflict notice names an evaluation or a window.
    init(kind: NotificationItem.Kind?, userInfo: [AnyHashable: Any]) {
        let evaluation = JSONValues.integer(userInfo["evaluation_id"]).map { PushRoute.evaluation(id: Int64($0)) }
        let window = JSONValues.date(userInfo["window_begin"]).map {
            PushRoute.slotWindow(begin: $0, end: JSONValues.date(userInfo["window_end"]))
        }
        let exam = JSONValues.integer(userInfo["exam_id"]).map { PushRoute.exam(id: Int64($0)) }
        switch kind {
        case .evaluationCreated, .evaluationCancelled, .evaluationRescheduled, .evaluationReminder:
            self = evaluation ?? .week
        case .slotReminder:
            self = window ?? .week
        case .conflict:
            self = evaluation ?? window ?? .week
        case .examReminder, .examConflict, .examSlotOpen:
            self = exam ?? .week
        case .dailyDigest:
            self = (userInfo["date"] as? String).flatMap(LocalDate.init(apiString:)).map(PushRoute.day) ?? .week
        case .intraTokenInvalid:
            self = .login
        case nil:
            self = .week
        }
    }

    /// The route of a row of the history (docs/app-ios.md §4), the same as the push about it would have; nil for a
    /// row that opens nothing (the daily digest, the expired login, a kind this app does not know).
    init?(_ item: NotificationItem) {
        if let id = item.evaluationID {
            self = .evaluation(id: id)
        } else if let id = item.examID {
            self = .exam(id: id)
        } else if let begin = item.slotWindowBegin {
            self = .slotWindow(begin: begin, end: item.slotWindowEnd)
        } else {
            return nil
        }
    }
}
