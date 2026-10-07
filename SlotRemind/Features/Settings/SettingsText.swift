import Foundation

/// The Settings tab's words (docs/app-ios.md §4, §8): how leads, languages and failed saves are said. Numbers and
/// durations go through `FormatStyle`, sentences through the String Catalog; nothing is put together by hand.
enum SettingsText {
    /// "1 day", "2 hours", "15 minutes": one lead, as the picker's rows name it.
    static func leadName(_ minutes: Int, locale: Locale) -> String {
        Duration.seconds(minutes * 60)
            .formatted(.units(allowed: [.days, .hours, .minutes], width: .wide).locale(locale))
    }

    /// "1 day, 1 hr, 15 min": the leads a settings row sums up, descending; "Off" when there are none.
    static func leadsSummary(_ leads: [Int], locale: Locale) -> String {
        guard !leads.isEmpty else {
            return String(localized: "Off", comment: "Settings: a reminder or feature that is turned off")
        }
        let names = LeadMinutes.normalized(leads).map {
            Duration.seconds($0 * 60)
                .formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated).locale(locale))
        }
        return names.formatted(.list(type: .and, width: .narrow).locale(locale))
    }

    /// Why a number of minutes could not be added, under the custom field.
    static func inputIssueMessage(_ issue: LeadMinutes.InputIssue) -> String {
        switch issue {
        case .notANumber:
            String(localized: "Enter a number of minutes.", comment: "Reminder picker, under the custom field")
        case .outOfRange:
            String(
                localized: "Between 1 and 10,080 minutes (a week).",
                comment: "Reminder picker, under the custom field: the number is outside the server's range")
        case .alreadyThere:
            String(
                localized: "This reminder is already on.",
                comment: "Reminder picker, under the custom field: the same number of minutes is already chosen")
        case .tooMany:
            String(
                localized: "At most 10 reminders.",
                comment: "Reminder picker: the server takes ten leads at most")
        }
    }

    /// "Korean", "한국어": the language the server renders notifications in, named in the app's language.
    static func languageName(_ locale: ServerLocale, in displayLocale: Locale) -> String {
        displayLocale.localizedString(forLanguageCode: locale.rawValue) ?? locale.rawValue
    }

    /// One line under a section whose change did not get through.
    static func saveFailureMessage(_ failure: APIFailure) -> String {
        switch failure {
        case .network:
            String(
                localized: "Offline — this change was not saved.",
                comment: "Settings, under a section: the server could not be reached, the previous value is back")
        case .validation:
            String(
                localized: "The server did not accept this change.",
                comment: "Settings, under a section: the server answered 400, the previous value is back")
        default:
            failure.message
        }
    }
}
