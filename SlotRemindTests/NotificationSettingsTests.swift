import APIClient
import Foundation
import Testing

@testable import SlotRemind

/// The settings model (docs/app-ios.md §4): the server's rules for leads, the quiet hours, the digest minute as the
/// picker holds it, and the round trip through the generated schema.
@Suite("NotificationSettings")
struct NotificationSettingsTests {
    static let normalizationCases: [(input: [Int], expected: [Int])] = [
        ([15, 60, 1440], [1440, 60, 15]),
        ([60, 60, 15, 15, 1440], [1440, 60, 15]),
        ([], []),
        ([30], [30]),
        ([5, 10080, 1, 5], [10080, 5, 1]),
    ]

    @Test("leads are stored descending and unique, as the server keeps them", arguments: normalizationCases)
    func normalized(input: [Int], expected: [Int]) {
        #expect(LeadMinutes.normalized(input) == expected)
    }

    @Test("toggling a preset adds it or takes it away, normalized")
    func toggling() {
        #expect(LeadMinutes.toggling(120, in: [1440, 60, 15]) == [1440, 120, 60, 15])
        #expect(LeadMinutes.toggling(60, in: [1440, 60, 15]) == [1440, 15])
        #expect(LeadMinutes.custom(in: [1440, 90, 60, 7]) == [90, 7], "what is not a preset, descending")
    }

    static let parseCases: [(text: String, leads: [Int], expected: Result<Int, LeadMinutes.InputIssue>)] = [
        ("90", [1440, 60], .success(90)),
        (" 45 ", [1440], .success(45)),
        ("1", [], .success(1)),
        ("10080", [], .success(10080)),
        ("0", [], .failure(.outOfRange)),
        ("10081", [], .failure(.outOfRange)),
        ("-5", [], .failure(.outOfRange)),
        ("abc", [], .failure(.notANumber)),
        ("", [], .failure(.notANumber)),
        ("1.5", [], .failure(.notANumber)),
        ("60", [1440, 60], .failure(.alreadyThere)),
        ("7", [1, 2, 3, 4, 5, 6, 8, 9, 10, 11], .failure(.tooMany)),
        ("3", [1, 2, 3, 4, 5, 6, 8, 9, 10, 11], .failure(.alreadyThere)),
    ]

    @Test(
        "a typed lead is a whole number of minutes in the server's range, new, and within the ten",
        arguments: parseCases)
    func parse(text: String, leads: [Int], expected: Result<Int, LeadMinutes.InputIssue>) {
        #expect(LeadMinutes.parse(text, addingTo: leads) == expected)
    }

    static let quietHoursCases: [(start: Int, end: Int, crosses: Bool, valid: Bool)] = [
        (1380, 480, true, true),
        (480, 1380, false, true),
        (0, 1439, false, true),
        (1439, 0, true, true),
        (600, 600, false, false),
        (-1, 480, false, false),
        (480, 1440, false, false),
    ]

    @Test("quiet hours may cross midnight but not start and end at the same minute", arguments: quietHoursCases)
    func quietHours(start: Int, end: Int, crosses: Bool, valid: Bool) {
        let hours = QuietHours(startMinute: start, endMinute: end)
        #expect(hours.crossesMidnight == crosses)
        #expect(hours.isValid == valid)
    }

    static let pickerCases: [(minute: Int, shown: (hour: Int, minute: Int), back: Int)] = [
        (480, (8, 0), 480),
        (0, (0, 0), 0),
        (1425, (23, 45), 1425),
        (1380, (23, 0), 1380),
        // A minute off the quarter hour (another client stored it) shows as it is and snaps when picked.
        (1439, (23, 59), 1425),
        (497, (8, 17), 495),
    ]

    @Test("the digest and quiet hour minutes go through the quarter hour picker and back", arguments: pickerCases)
    func picker(minute: Int, shown: (hour: Int, minute: Int), back: Int) {
        let date = QuarterHour.pickerDate(forMinute: minute)
        let components = TimeRules.calendar(in: .gmt).dateComponents([.hour, .minute], from: date)
        #expect(components.hour == shown.hour && components.minute == shown.minute)
        #expect(QuarterHour.minute(forPickerDate: date, isEnd: false) == back)
    }

    @Test(
        "the defaults are the server's: a day, an hour and a quarter before an evaluation, half an hour before a slot")
    func defaults() {
        let defaults = NotificationSettings.defaults
        #expect(defaults.evaluationLeads == [1440, 60, 15] && defaults.slotLeads == [30])
        #expect(defaults.notifyEvaluationCreated && defaults.notifyEvaluationCancelled && defaults.notifyConflict)
        #expect(defaults.dailyDigestMinute == nil && defaults.quietHours == nil)
    }

    @Test("the schema converts both ways, leads normalized, quiet hours and the digest optional")
    func schemaRoundTrip() throws {
        let schema = Components.Schemas.NotificationSettings(
            eval_reminder_leads: [15, 1440, 15], slot_reminder_leads: [], notify_eval_created: false,
            notify_eval_cancelled: true, notify_conflict: false, daily_digest_minute: 540,
            quiet_hours: .init(value1: .init(start_minute: 1380, end_minute: 480)))
        let settings = NotificationSettings(schema)
        #expect(settings.evaluationLeads == [1440, 15] && settings.slotLeads.isEmpty)
        #expect(!settings.notifyEvaluationCreated && settings.notifyEvaluationCancelled && !settings.notifyConflict)
        #expect(settings.dailyDigestMinute == 540)
        #expect(settings.quietHours == QuietHours(startMinute: 1380, endMinute: 480))

        let back = settings.schema
        #expect(back.eval_reminder_leads == [1440, 15] && back.slot_reminder_leads == [])
        #expect(back.daily_digest_minute == 540)
        #expect(back.quiet_hours?.value1.start_minute == 1380 && back.quiet_hours?.value1.end_minute == 480)

        var off = settings
        off.dailyDigestMinute = nil
        off.quietHours = nil
        off.evaluationLeads = [60, 60, 1440]
        let encoded = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(off.schema)) as? [String: Any])
        let keys = Set(encoded.keys)
        let booleans: Set<String> = ["notify_eval_created", "notify_eval_cancelled", "notify_conflict"]
        #expect(
            !keys.contains("daily_digest_minute") && !keys.contains("quiet_hours"), "off is absent: off on the server")
        #expect(encoded["eval_reminder_leads"] as? [Int] == [1440, 60], "sent in the stored form")
        #expect(keys.isSuperset(of: booleans), "every boolean is said: a missing one is false on the server")
    }

    @Test("the fixture decodes to the defaults")
    func fixture() throws {
        let schema = try JSONDecoder().decode(
            Components.Schemas.NotificationSettings.self, from: Fixtures.data("settings"))
        #expect(NotificationSettings(schema) == .defaults)
    }

    // MARK: - Words

    @Test("leads are named and summed up with the locale's units")
    func words() {
        let en = Locale(identifier: "en_US")
        #expect(SettingsText.leadName(1440, locale: en) == "1 day")
        #expect(SettingsText.leadName(120, locale: en) == "2 hours")
        #expect(SettingsText.leadName(90, locale: en) == "1 hour, 30 minutes")
        #expect(SettingsText.leadName(15, locale: en) == "15 minutes")
        #expect(SettingsText.leadsSummary([15, 1440, 60], locale: en) == "1 day, 1 hr, 15 min")
        #expect(SettingsText.leadsSummary([], locale: en) == "Off")
        #expect(SettingsText.languageName(.ko, in: en) == "Korean")
        #expect(SettingsText.languageName(.fr, in: Locale(identifier: "ko_KR")) == "프랑스어")
    }

    @Test("a failed save says offline for no network, a refusal for a 400, and the usual otherwise")
    func failureWords() {
        #expect(SettingsText.saveFailureMessage(.network).hasPrefix("Offline"))
        #expect(
            SettingsText.saveFailureMessage(.validation(["quiet_hours": "x"]))
                == "The server did not accept this change.")
        #expect(SettingsText.saveFailureMessage(.serverError) == APIFailure.serverError.message)
        #expect(SettingsText.inputIssueMessage(.tooMany) == "At most 10 reminders.")
    }
}
