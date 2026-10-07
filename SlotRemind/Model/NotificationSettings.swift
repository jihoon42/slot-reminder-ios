import APIClient
import Foundation

/// The user's notification settings (docs/app-ios.md §4): `Components.Schemas.NotificationSettings` converted once.
/// The server replaces the whole row on every PUT and reads a missing boolean as false, so this is what is sent,
/// whole, after every change — never a field on its own.
struct NotificationSettings: Equatable, Hashable, Sendable {
    /// Minutes before an evaluation begins, descending and without repeats (`LeadMinutes.normalized`).
    var evaluationLeads: [Int]
    /// Minutes before an open, unbooked slot window begins.
    var slotLeads: [Int]
    var notifyEvaluationCreated: Bool
    var notifyEvaluationCancelled: Bool
    var notifyConflict: Bool
    /// The minute of the day the daily summary goes out, in the server's zone (`User.timeZoneIdentifier`); nil
    /// when it is off.
    var dailyDigestMinute: Int?
    /// nil when there are none.
    var quietHours: QuietHours?

    /// What a new account has (data-model.md §3): a day, an hour and a quarter of an hour before an evaluation,
    /// half an hour before an open slot, every kind on, no summary, no quiet hours.
    static let defaults = NotificationSettings(
        evaluationLeads: [1440, 60, 15], slotLeads: [30], notifyEvaluationCreated: true,
        notifyEvaluationCancelled: true, notifyConflict: true, dailyDigestMinute: nil, quietHours: nil)

    /// The same settings in the form the server stores: leads descending and unique.
    var normalized: NotificationSettings {
        var copy = self
        copy.evaluationLeads = LeadMinutes.normalized(evaluationLeads)
        copy.slotLeads = LeadMinutes.normalized(slotLeads)
        return copy
    }
}

/// A span of the day the server holds non-urgent notifications back in (data-model.md §6): local minutes of the
/// server's zone, and it may run past midnight — 23:00 to 08:00 is 1380 → 480. Reminders ignore it.
struct QuietHours: Equatable, Hashable, Sendable {
    static let minuteRange = 0..<TimeRules.minutesPerDay
    /// 23:00 – 08:00, what the switch turns on.
    static let standard = QuietHours(startMinute: 1380, endMinute: 480)

    var startMinute: Int
    var endMinute: Int

    /// The span ends on the next day.
    var crossesMidnight: Bool { endMinute < startMinute }

    /// What the server takes: both minutes in the day, and not the same one — "omit quiet_hours to turn it off".
    var isValid: Bool {
        Self.minuteRange.contains(startMinute) && Self.minuteRange.contains(endMinute) && startMinute != endMinute
    }
}

/// The rules the server keeps for reminder leads (`notifications.go`): minutes between one and a week, at most ten,
/// stored descending without repeats. The picker offers presets and takes any other number of minutes.
enum LeadMinutes {
    static let range = 1...10080
    static let maxCount = 10
    /// A day, two hours, an hour, half an hour, a quarter of an hour: the picker's rows.
    static let presets = [1440, 120, 60, 30, 15]

    /// Why a number of minutes the user typed cannot be added.
    enum InputIssue: Error, Equatable, Sendable {
        case notANumber
        case outOfRange
        case alreadyThere
        case tooMany
    }

    /// Unique and descending, as the server stores them.
    static func normalized(_ leads: [Int]) -> [Int] {
        Array(Set(leads)).sorted(by: >)
    }

    /// `leads` with `lead` added or, when it is there, taken away; normalized.
    static func toggling(_ lead: Int, in leads: [Int]) -> [Int] {
        if leads.contains(lead) {
            return normalized(leads.filter { $0 != lead })
        }
        return normalized(leads + [lead])
    }

    /// The leads of `leads` that are not presets, descending: the picker's "custom" rows.
    static func custom(in leads: [Int]) -> [Int] {
        normalized(leads.filter { !presets.contains($0) })
    }

    /// What the user typed into the custom field, as a lead that can be added to `leads`.
    static func parse(_ text: String, addingTo leads: [Int]) -> Result<Int, InputIssue> {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let minutes = Int(trimmed) else { return .failure(.notANumber) }
        guard range.contains(minutes) else { return .failure(.outOfRange) }
        guard !leads.contains(minutes) else { return .failure(.alreadyThere) }
        guard leads.count < maxCount else { return .failure(.tooMany) }
        return .success(minutes)
    }
}

// MARK: - From and to the generated schema

extension NotificationSettings {
    init(_ schema: Components.Schemas.NotificationSettings) {
        evaluationLeads = LeadMinutes.normalized(schema.eval_reminder_leads)
        slotLeads = LeadMinutes.normalized(schema.slot_reminder_leads)
        notifyEvaluationCreated = schema.notify_eval_created
        notifyEvaluationCancelled = schema.notify_eval_cancelled
        notifyConflict = schema.notify_conflict
        dailyDigestMinute = schema.daily_digest_minute
        quietHours = schema.quiet_hours.map {
            QuietHours(startMinute: $0.value1.start_minute, endMinute: $0.value1.end_minute)
        }
    }

    /// The whole object the PUT carries.
    var schema: Components.Schemas.NotificationSettings {
        Components.Schemas.NotificationSettings(
            eval_reminder_leads: LeadMinutes.normalized(evaluationLeads),
            slot_reminder_leads: LeadMinutes.normalized(slotLeads),
            notify_eval_created: notifyEvaluationCreated,
            notify_eval_cancelled: notifyEvaluationCancelled,
            notify_conflict: notifyConflict,
            daily_digest_minute: dailyDigestMinute,
            quiet_hours: quietHours.map {
                .init(value1: .init(start_minute: $0.startMinute, end_minute: $0.endMinute))
            }
        )
    }
}
