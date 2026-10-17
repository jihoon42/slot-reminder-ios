import Foundation
import Testing

@testable import SlotRemind

/// The Home tab's words (docs/app-ios.md §4 "Home") in English, the scheme's test language: amounts of logtime,
/// the month and the days, the footer sentences, an exam row's second line.
@Suite("HomeText")
struct HomeTextTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let english = Locale(identifier: "en_US")
    /// Wednesday 2026-10-07 12:00 KST.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    /// ICU's spaces (thin, no-break) differ between OS versions: compared as plain spaces.
    static func plain(_ text: String) -> String {
        text.replacing(/\s/, with: " ")
    }

    static let timeCases: [(Int, String)] = [
        (0, "0 min"), (1800, "30 min"), (3600, "1 hr"), (171_000, "47 hr, 30 min"), (-5, "0 min"),
    ]

    @Test("an amount of logtime in hours and minutes", arguments: timeCases)
    func time(seconds: Int, expected: String) {
        #expect(Self.plain(HomeText.time(seconds, locale: Self.english)) == expected)
    }

    @Test("whole hours for a mark or a cap; the month and a day in the month's zone")
    func titles() {
        #expect(Self.plain(HomeText.hours(40, locale: Self.english)) == "40 hr")
        #expect(Self.plain(HomeText.hours(12, locale: Self.english)) == "12 hr")
        let month = LocalDate(year: 2026, month: 10, day: 1)
        #expect(HomeText.monthTitle(month, timeZone: Self.seoul, locale: Self.english) == "October 2026")
        let day = LocalDate(year: 2026, month: 10, day: 5)
        #expect(Self.plain(HomeText.dayTitle(day, timeZone: Self.seoul, locale: Self.english)) == "Mon, Oct 5")
    }

    @Test("the sentences: logged, updated, what is left, the cap, what went over it, the pace")
    func sentences() {
        #expect(Self.plain(HomeText.logged(176_100, locale: Self.english)) == "48 hr, 55 min logged")
        #expect(
            HomeText.updated(asOf: Self.now.addingTimeInterval(-1500), now: Self.now, locale: Self.english)
                == "Updated 25 minutes ago")
        #expect(HomeText.updated(asOf: Self.now, now: Self.now, locale: Self.english) == "Updated just now")
        #expect(HomeText.updated(asOf: nil, now: Self.now, locale: Self.english) == "Not read from the intra yet.")
        #expect(Self.plain(HomeText.remaining(27_000, locale: Self.english)) == "7 hr, 30 min to go")
        #expect(HomeText.reached == "Reached")
        #expect(Self.plain(HomeText.capNote(capHours: 12, locale: Self.english)) == "Days count up to 12 hr each.")
        #expect(
            Self.plain(HomeText.overCapNote(uncountedSeconds: 5100, days: 1, locale: Self.english))
                == "On 1 day, 1 hr, 25 min went over the cap and did not count.")
        #expect(
            Self.plain(HomeText.overCapNote(uncountedSeconds: 7200, days: 2, locale: Self.english))
                == "On 2 days, 2 hr went over the cap and did not count.")
        #expect(
            Self.plain(HomeText.paceNote(daysLeft: 15, secondsPerDay: 7800, baselineHours: 80, locale: Self.english))
                == "15 days left · 2 hr, 10 min a day reaches 80 hr.")
        #expect(
            Self.plain(HomeText.paceNote(daysLeft: 1, secondsPerDay: 3600, baselineHours: 40, locale: Self.english))
                == "1 day left · 1 hr a day reaches 40 hr.")
        #expect(HomeText.daysLeftNote(daysLeft: 15) == "15 days left this month.")
        #expect(HomeText.daysLeftNote(daysLeft: 1) == "1 day left this month.")
    }

    static func exam(from begin: TimeInterval, to end: TimeInterval, location: String?) -> Exam {
        Exam(
            id: 1, name: "Exam Rank 02", beginAt: now.addingTimeInterval(begin), endAt: now.addingTimeInterval(end),
            location: location, campusID: nil, conflicts: [], openSlotWindows: [])
    }

    @Test("an exam row's second line: when, where, how far away — without a place, and Now once begun")
    func examSubtitle() {
        // The distance is relative to the real clock (`Date.RelativeFormatStyle` has no anchor), as in the Upcoming
        // rows: the test takes it from the same style.
        let ahead = Self.exam(from: 27 * 3600, to: 30 * 3600, location: "Cluster 3")
        let distance = ahead.beginAt.formatted(.relative(presentation: .named).locale(Self.english))
        #expect(
            Self.plain(HomeText.examSubtitle(ahead, now: Self.now, timeZone: Self.seoul, locale: Self.english))
                == Self.plain("Thu, Oct 8, 3:00 – 6:00 PM · Cluster 3 · \(distance)"))
        let nowhere = Self.exam(from: 27 * 3600, to: 30 * 3600, location: nil)
        #expect(
            Self.plain(HomeText.examSubtitle(nowhere, now: Self.now, timeZone: Self.seoul, locale: Self.english))
                == Self.plain("Thu, Oct 8, 3:00 – 6:00 PM · \(distance)"))
        let underWay = Self.exam(from: -1800, to: 7200, location: "Cluster 3")
        #expect(
            Self.plain(HomeText.examSubtitle(underWay, now: Self.now, timeZone: Self.seoul, locale: Self.english))
                == "Wed, Oct 7, 11:30 AM – 2:00 PM · Cluster 3 · Now")
        #expect(Self.plain(HomeText.length(of: ahead, locale: Self.english)) == "3 hr")
    }
}
