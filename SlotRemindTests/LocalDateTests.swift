import Foundation
import Testing

@testable import SlotRemind

/// A day without a zone (docs/app-ios.md §5.4): the wire format both ways, and a day that stays the same day on a
/// device in any zone.
@Suite("LocalDate")
struct LocalDateTests {
    /// Zones from UTC−10 to UTC+14, with and without summer time.
    static let zones = [
        "Pacific/Honolulu", "America/Los_Angeles", "America/Sao_Paulo", "UTC", "Europe/Paris", "Asia/Seoul",
        "Australia/Lord_Howe", "Pacific/Auckland", "Pacific/Kiritimati",
    ].compactMap(TimeZone.init(identifier:))

    static let days = [
        LocalDate(year: 2026, month: 9, day: 1), LocalDate(year: 2026, month: 12, day: 31),
        LocalDate(year: 2027, month: 1, day: 1), LocalDate(year: 2024, month: 2, day: 29),
        LocalDate(year: 2026, month: 10, day: 25),  // the clocks go back in Europe
        LocalDate(year: 2026, month: 3, day: 8),  // and forward in America
    ]

    @Test("the wire format is YYYY-MM-DD and reads back as the same day", arguments: days)
    func wireFormat(day: LocalDate) {
        let text = day.apiString
        #expect(text.count == 10)
        #expect(LocalDate(apiString: text) == day)
    }

    static let parsingCases: [(String, LocalDate?)] = [
        ("2026-09-01", LocalDate(year: 2026, month: 9, day: 1)),
        ("2024-02-29", LocalDate(year: 2024, month: 2, day: 29)),
        ("2026-02-30", nil),  // the parser alone would read the 2nd of March
        ("2026-13-01", nil),
        ("2026-9-1", nil),
        ("20260901", nil),
        ("2026-09-01T00:00:00Z", nil),
        ("2026-09-01 ", nil),
        ("", nil),
    ]

    @Test("the parser takes the spec's form and nothing looser", arguments: parsingCases)
    func parsing(text: String, expected: LocalDate?) {
        #expect(LocalDate(apiString: text) == expected)
    }

    @Test("a day round-trips through its start in any zone", arguments: zones)
    func roundTrip(zone: TimeZone) {
        for day in Self.days {
            let start = day.startOfDay(in: zone)
            #expect(LocalDate(start, in: zone) == day, "\(day.apiString) in \(zone.identifier)")
            // The day's first moment really is on that day: a minute earlier is the day before.
            #expect(LocalDate(start.addingTimeInterval(-60), in: zone) == day.adding(days: -1), "\(zone.identifier)")
            #expect(TimeRules.startOfDay(start, in: zone) == start, "\(zone.identifier)")
        }
    }

    @Test("the same instant is another day on the other side of the date line")
    func instantsDiffer() throws {
        let honolulu = try #require(TimeZone(identifier: "Pacific/Honolulu"))
        let kiritimati = try #require(TimeZone(identifier: "Pacific/Kiritimati"))
        // 2026-09-01T00:00Z.
        let instant = Date(timeIntervalSince1970: 1_788_220_800)
        #expect(LocalDate(instant, in: honolulu) == LocalDate(year: 2026, month: 8, day: 31))
        #expect(LocalDate(instant, in: kiritimati) == LocalDate(year: 2026, month: 9, day: 1))
        #expect(LocalDate(instant, in: .gmt).apiString == "2026-09-01")
    }

    @Test("days compare by year, month and day")
    func ordering() {
        let a = LocalDate(year: 2026, month: 9, day: 30)
        let b = LocalDate(year: 2026, month: 10, day: 1)
        let c = LocalDate(year: 2027, month: 1, day: 1)
        #expect(a < b && b < c)
        #expect(!(b < a))
        #expect([c, a, b].sorted() == [a, b, c])
    }

    @Test(
        "months are added by the calendar, clamped to the month's last day",
        arguments: [
            (LocalDate(year: 2026, month: 10, day: 7), 4, LocalDate(year: 2027, month: 2, day: 7)),
            (LocalDate(year: 2026, month: 10, day: 31), 4, LocalDate(year: 2027, month: 2, day: 28)),
            (LocalDate(year: 2024, month: 11, day: 30), 3, LocalDate(year: 2025, month: 2, day: 28)),
            (LocalDate(year: 2026, month: 3, day: 1), -1, LocalDate(year: 2026, month: 2, day: 1)),
            (LocalDate(year: 2026, month: 1, day: 15), -7, LocalDate(year: 2025, month: 6, day: 15)),
        ]
    )
    func addingMonths(day: LocalDate, months: Int, expected: LocalDate) {
        #expect(day.adding(months: months) == expected)
    }

    @Test("days are added across month and year ends")
    func addingDays() {
        #expect(LocalDate(year: 2026, month: 12, day: 31).adding(days: 1) == LocalDate(year: 2027, month: 1, day: 1))
        #expect(LocalDate(year: 2026, month: 3, day: 1).adding(days: -1) == LocalDate(year: 2026, month: 2, day: 28))
        #expect(LocalDate(year: 2024, month: 3, day: 1).adding(days: -1) == LocalDate(year: 2024, month: 2, day: 29))
    }
}
