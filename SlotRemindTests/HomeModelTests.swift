import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The Home tab's model types (docs/app-ios.md §4 "Home", §6) from fixtures: a month of logtime, the exams, what is
/// optional and what is refused — and the selection of the exams to show.
@Suite("Home model")
struct HomeModelTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// Wednesday 2026-10-07 12:00 KST.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    static func logtime(_ fixture: String) throws -> LogtimeMonth? {
        LogtimeMonth(try Fixtures.decode(Components.Schemas.LogtimeMonth.self, from: fixture))
    }

    static func exams(_ fixture: String) throws -> ExamList {
        ExamList(try Fixtures.decode(Components.Schemas.ExamList.self, from: fixture))
    }

    @Test("a month converts: the first day, the zone, the days as local dates, the marks and the cap")
    func logtimeConversion() throws {
        let month = try #require(try Self.logtime("logtime"))
        #expect(month.month == LocalDate(year: 2026, month: 10, day: 1) && month.month.monthString == "2026-10")
        #expect(month.timeZoneIdentifier == "Asia/Seoul" && month.timeZone == Self.seoul)
        #expect(month.isEnabled && month.asOf == Date(timeIntervalSince1970: 1_791_340_800))
        #expect(month.days.map(\.date.day) == [1, 2, 3, 5, 6, 7])
        #expect(
            month.days[3]
                == LogtimeDay(date: LocalDate(year: 2026, month: 10, day: 5), seconds: 48600, countedSeconds: 43200))
        #expect(month.totalSeconds == 140_400 && month.countedSeconds == 135_000)
        #expect(month.baselineHours == [40, 80] && month.dailyCapHours == 12)
    }

    @Test("a campus without a cap or marks, an account the mirror is off for, a month not read yet")
    func logtimeVariants() throws {
        let plain = try #require(try Self.logtime("logtime-no-cap"))
        #expect(plain.dailyCapHours == nil && plain.baselineHours.isEmpty && plain.asOf != nil)
        #expect(plain.timeZoneIdentifier == "Europe/Paris")
        let disabled = try #require(try Self.logtime("logtime-disabled"))
        #expect(!disabled.isEnabled && disabled.asOf == nil && disabled.days.isEmpty)
        let pending = try #require(try Self.logtime("logtime-pending"))
        #expect(pending.isEnabled && pending.asOf == nil && pending.baselineHours == [40, 80])
        #expect(try Self.logtime("logtime-bad-month") == nil, "a month that is not YYYY-MM cannot be shown")
    }

    static let firstDayOfMonthCases: [(String, LocalDate?)] = [
        ("2026-10", LocalDate(year: 2026, month: 10, day: 1)), ("2026-01", LocalDate(year: 2026, month: 1, day: 1)),
        ("2026-1", nil), ("2026-13", nil), ("2026-00", nil), ("2026-10-05", nil), ("26-10", nil), ("", nil),
        ("2026/10", nil),
    ]

    @Test(
        "YYYY-MM and nothing else",
        arguments: firstDayOfMonthCases
    )
    func firstDayOfMonth(text: String, expected: LocalDate?) {
        #expect(LocalDate(firstDayOfMonth: text) == expected)
    }

    @Test("the exams convert: times, the optional place, the conflicts as the agenda's, the open windows")
    func examsConversion() throws {
        let list = try Self.exams("exams")
        #expect(list.isEnabled && list.asOf == Date(timeIntervalSince1970: 1_791_334_800))
        #expect(list.items.map(\.id) == [7301, 7302])
        let exam = list.items[0]
        #expect(exam.name == "Exam Rank 02" && exam.location == "Cluster 3" && exam.campusID == 78)
        #expect(exam.beginAt == Date(timeIntervalSince1970: 1_791_439_200))
        #expect(exam.endAt == Date(timeIntervalSince1970: 1_791_450_000))
        #expect(
            exam.conflicts.map(\.kind) == [.event, .classOccurrence]
                && exam.conflicts.map(\.title) == ["Dentist", "Operating systems"])
        #expect(exam.hasConflict && exam.hasOpenSlots)
        #expect(
            exam.openSlotWindows == [
                ExamSlotWindow(
                    beginAt: Date(timeIntervalSince1970: 1_791_442_800),
                    endAt: Date(timeIntervalSince1970: 1_791_446_400), chunkCount: 4)
            ])
        let plain = list.items[1]
        #expect(plain.location == nil && plain.campusID == nil && !plain.hasConflict && !plain.hasOpenSlots)
        #expect(try Self.exams("exams-empty").items.isEmpty)
        let disabled = try Self.exams("exams-disabled")
        #expect(!disabled.isEnabled && disabled.asOf == nil && disabled.items.isEmpty)
    }

    static func exam(_ id: Int64, from begin: TimeInterval, to end: TimeInterval) -> Exam {
        Exam(
            id: id, name: "Exam", beginAt: now.addingTimeInterval(begin), endAt: now.addingTimeInterval(end),
            location: nil, campusID: nil, conflicts: [], openSlotWindows: [])
    }

    @Test("the exams shown: not over, under way included, by start, each once")
    func selection() {
        let exams = [
            Self.exam(3, from: 7200, to: 10800), Self.exam(1, from: -3600, to: 0), Self.exam(2, from: -3600, to: 1),
            Self.exam(4, from: 3600, to: 7200), Self.exam(4, from: 3600, to: 7200), Self.exam(5, from: 3600, to: 9000),
        ]
        #expect(ExamSelection.upcoming(exams, now: Self.now).map(\.id) == [2, 4, 5, 3])
        #expect(ExamSelection.upcoming([], now: Self.now).isEmpty)
    }
}
