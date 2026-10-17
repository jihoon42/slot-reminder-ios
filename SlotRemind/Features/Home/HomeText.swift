import Foundation

/// The Home tab's words (docs/app-ios.md §4 "Home"): hours and minutes through `FormatStyle`, sentences through the
/// String Catalog; nothing is put together by hand (app-ios.md §5.4, §8).
enum HomeText {
    /// "47 hr, 30 min": an amount of logtime, in hours and minutes.
    static func time(_ seconds: Int, locale: Locale) -> String {
        Duration.seconds(max(seconds, 0))
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(locale))
    }

    /// "40 hr": a baseline or a cap, in whole hours.
    static func hours(_ hours: Int, locale: Locale) -> String {
        Duration.seconds(hours * 3600).formatted(.units(allowed: [.hours], width: .abbreviated).locale(locale))
    }

    /// "October 2026": the month the logtime is of, in its own zone.
    static func monthTitle(_ month: LocalDate, timeZone: TimeZone, locale: Locale) -> String {
        month.startOfDay(in: timeZone)
            .formatted(
                Date.FormatStyle(locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone)
                    .month(.wide).year())
    }

    /// "Mon, Oct 5": a day of the month, in its own zone.
    static func dayTitle(_ day: LocalDate, timeZone: TimeZone, locale: Locale) -> String {
        day.startOfDay(in: timeZone)
            .formatted(
                Date.FormatStyle(locale: locale, calendar: TimeRules.calendar(in: timeZone), timeZone: timeZone)
                    .weekday(.abbreviated).month(.abbreviated).day())
    }

    /// "48 hr, 55 min logged": the intra's total, said when the cap took something off it.
    static func logged(_ totalSeconds: Int, locale: Locale) -> String {
        let amount = time(totalSeconds, locale: locale)
        return String(
            localized: "\(amount) logged",
            comment: "Home, logtime: the time the intra logged, shown when the daily cap cut some of it")
    }

    /// "Updated 25 minutes ago", or the line for a mirror that has not read the intra yet.
    static func updated(asOf: Date?, now: Date, locale: Locale) -> String {
        guard let asOf else { return notReadYet }
        let when = WeekStatusText.relative(asOf, now: now, locale: locale)
        return String(
            localized: "Updated \(when)",
            comment: "Home: when the server last read the logtime or the exams from the intra, as a relative time")
    }

    /// The worker has not read the intra for this account yet (`as_of` null).
    static var notReadYet: String {
        String(
            localized: "Not read from the intra yet.",
            comment: "Home: the mirror is on for the account but the server has not read the intra yet")
    }

    /// "7 hr, 30 min to go": what is left to a baseline.
    static func remaining(_ seconds: Int, locale: Locale) -> String {
        let amount = time(seconds, locale: locale)
        return String(localized: "\(amount) to go", comment: "Home, baseline row: the time left to the mark")
    }

    /// The baseline is reached.
    static var reached: String {
        String(localized: "Reached", comment: "Home, baseline row: the month's counted time is at the mark")
    }

    /// "Days count up to 12 hr each.": the campus's cap, as a footer.
    static func capNote(capHours: Int, locale: Locale) -> String {
        let cap = hours(capHours, locale: locale)
        return String(
            localized: "Days count up to \(cap) each.", comment: "Home, logtime footer: the campus's daily cap")
    }

    /// "On 1 day, 1 hr, 25 min went over the cap and did not count." The count comes first: the plural rule of
    /// the catalog reads the first number.
    static func overCapNote(uncountedSeconds: Int, days: Int, locale: Locale) -> String {
        let amount = time(uncountedSeconds, locale: locale)
        return String(
            localized: "On \(days) days, \(amount) went over the cap and did not count.",
            comment: "Home, logtime footer: on how many days the daily cap cut time, and how much")
    }

    /// "15 days left · 2 hr, 10 min a day reaches 80 hr."
    static func paceNote(daysLeft: Int, secondsPerDay: Int, baselineHours: Int, locale: Locale) -> String {
        let perDay = time(secondsPerDay, locale: locale)
        let mark = hours(baselineHours, locale: locale)
        return String(
            localized: "\(daysLeft) days left · \(perDay) a day reaches \(mark).",
            comment:
                "Home, logtime footer: the days left this month, then what a day has to count to reach the next mark")
    }

    /// "15 days left this month.": with every mark reached, what the pace line said of the month.
    static func daysLeftNote(daysLeft: Int) -> String {
        String(
            localized: "\(daysLeft) days left this month.",
            comment: "Home, logtime footer: the days left this month, once every mark is reached")
    }

    /// "Fri, Oct 17, 10:00 AM – 1:00 PM · Cluster 3 · in 2 days": an exam row's second line; without a location
    /// when the intra gives none, "Now" once the exam has begun.
    static func examSubtitle(_ exam: Exam, now: Date, timeZone: TimeZone, locale: Locale) -> String {
        let when = DetailText.timeRange(from: exam.beginAt, to: exam.endAt, timeZone: timeZone, locale: locale)
        let remaining: String
        if exam.beginAt <= now {
            remaining = String(localized: "Now", comment: "Upcoming row: the item has started and is not over")
        } else {
            remaining = exam.beginAt.formatted(.relative(presentation: .named).locale(locale))
        }
        if let location = exam.location {
            return String(
                localized: "\(when) · \(location) · \(remaining)",
                comment: "Upcoming row subtitle: time range · detail (role, length or place) · time left")
        }
        return String(
            localized: "\(when) · \(remaining)",
            comment: "Upcoming row subtitle without a detail: time range · time left")
    }

    /// "3 hr": how long an exam lasts.
    static func length(of exam: Exam, locale: Locale) -> String {
        DetailText.length(from: exam.beginAt, to: exam.endAt, locale: locale)
    }
}
