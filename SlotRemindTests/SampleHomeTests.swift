import APIClient
import Foundation
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The Home tab's part of the `-uiTesting` server (docs/app-ios.md §9): the month of logtime laid down like the
/// server's demo seed, the weekly exam with what it overlaps, and both through the generated client.
@MainActor
@Suite("Sample logtime and exams")
struct SampleHomeTests {
    nonisolated static let seoul = SampleAgendaTests.seoul
    /// Wednesday 2026-10-07 12:00 KST.
    nonisolated static let now = SampleAgendaTests.at(7, 12)
    /// Monday 2026-10-05 00:00 KST.
    nonisolated static let weekStart = SampleAgendaTests.weekStart

    @Test("the month so far: weekdays by their day, Saturday three hours, no Sunday, today short, one day over the cap")
    func logtimeDays() {
        let days = SampleLogtime.days(now: Self.now, timeZone: Self.seoul)
        // October 2026 begins on a Thursday: 1 Thu, 2 Fri, 3 Sat, 4 Sun, 5 Mon, 6 Tue (the long day), 7 Wed (today).
        #expect(
            days.map(\.date) == ["2026-10-01", "2026-10-02", "2026-10-03", "2026-10-05", "2026-10-06", "2026-10-07"])
        #expect(days.map(\.seconds) == [6 * 3600, 7 * 3600, 3 * 3600, 6 * 3600, Int(13.5 * 3600), Int(2.5 * 3600)])
        #expect(days.map(\.counted_seconds) == [6 * 3600, 7 * 3600, 3 * 3600, 6 * 3600, 12 * 3600, Int(2.5 * 3600)])
        // The 1st itself: one day, today's, and no long day before it.
        let first = SampleLogtime.days(now: SampleAgendaTests.at(1, 10), timeZone: Self.seoul)
        #expect(first.map(\.seconds) == [Int(2.5 * 3600)])
        // The 5th, a Monday after a Sunday: the long day skips the Sunday back to Saturday the 3rd.
        let monday = SampleLogtime.days(now: SampleAgendaTests.at(5, 10), timeZone: Self.seoul)
        #expect(monday.map(\.seconds) == [6 * 3600, 7 * 3600, Int(13.5 * 3600), Int(2.5 * 3600)])
    }

    @Test("the month as the server answers it: enabled, the marks and the cap, the sums; another month is empty")
    func logtimeMonth() throws {
        let month = SampleLogtime.month(requested: nil, now: Self.now, asOf: Self.now, timeZone: Self.seoul)
        #expect(month.month == "2026-10" && month.time_zone == "Asia/Seoul" && month.enabled)
        #expect(month.baseline_hours == [40, 80] && month.daily_cap_hours == 12 && month.as_of == Self.now)
        #expect(month.total_seconds == 38 * 3600 && month.counted_seconds == Int(36.5 * 3600))
        let converted = try #require(LogtimeMonth(month))
        let summary = LogtimeSummary.make(converted, now: Self.now)
        #expect(summary.totalSeconds == month.total_seconds && summary.countedSeconds == month.counted_seconds)
        #expect(summary.daysOverCap == 1 && summary.daysLeft == 25)
        let september = SampleLogtime.month(requested: "2026-09", now: Self.now, asOf: Self.now, timeZone: Self.seoul)
        #expect(september.month == "2026-09" && september.days.isEmpty && september.total_seconds == 0)
    }

    @Test("the week's exam: Friday for three hours from the origin, over the Friday class and the Friday slot")
    func exam() {
        let items = SampleAgenda.week(start: Self.weekStart, originHour: 9, timeZone: Self.seoul, variant: .full)
        let exam = SampleExams.exam(weekStart: Self.weekStart, originHour: 9, timeZone: Self.seoul, items: items)
        #expect(exam.id == SampleExams.examID(weekStart: Self.weekStart))
        #expect(exam.name == "Exam Rank 02" && exam.location == "Cluster 3" && exam.campus_id == 78)
        #expect(exam.begin_at == SampleAgendaTests.at(9, 9) && exam.end_at == SampleAgendaTests.at(9, 12))
        #expect(exam.conflicts.map(\.title) == ["Operating systems"], "the Friday class, 11:00–12:30")
        #expect(exam.conflicts.map(\._type) == [._class])
        #expect(exam.open_slot_windows.map(\.begin_at) == [SampleAgendaTests.at(9, 10)])
        #expect(exam.open_slot_windows.map(\.chunk_count) == [1])
        let slot = SampleAgenda.fridaySlot(weekStart: Self.weekStart, originHour: 9, timeZone: Self.seoul)
        #expect(slot.begin == SampleAgendaTests.at(9, 10) && slot.end == SampleAgendaTests.at(9, 10, 15))
        let bare = SampleExams.exam(weekStart: Self.weekStart, originHour: 9, timeZone: Self.seoul, items: [])
        #expect(bare.conflicts.isEmpty && bare.open_slot_windows.isEmpty)
    }

    @Test("a range lists the exam of every week it touches, by start, cut to the range")
    func list() {
        let to = TimeRules.weekStart(Self.weekStart, offsetBy: 4, in: Self.seoul)
        let list = SampleExams.list(
            from: Self.weekStart, to: to, asOf: Self.now, originHour: 9, timeZone: Self.seoul, items: [])
        #expect(list.enabled && list.as_of == Self.now)
        #expect(list.items.count == 4)
        #expect(zip(list.items, list.items.dropFirst()).allSatisfy { $0.begin_at < $1.begin_at })
        #expect(Set(list.items.map(\.id)).count == 4)
        // From Saturday on, this week's Friday exam is over and out of the range.
        let saturday = TimeRules.day(Self.weekStart, offsetBy: 5, in: Self.seoul)
        let later = SampleExams.list(from: saturday, to: to, asOf: nil, originHour: 9, timeZone: Self.seoul, items: [])
        #expect(later.items.count == 3 && later.as_of == nil)
        #expect(
            later.items.first?.id
                == SampleExams.examID(weekStart: TimeRules.weekStart(Self.weekStart, offsetBy: 1, in: Self.seoul)))
    }

    @Test("through the client: both accounts get the month and the exams, with the account's own conflicts")
    func transport() async throws {
        let transport = UITestTransport(now: Self.now, timeZone: Self.seoul)
        let student = try SampleAgendaTests.client(transport, token: UITestTransport.sessionToken)
        let demo = try SampleAgendaTests.client(transport, token: UITestTransport.demoSessionToken)
        let month = try await student.getLogtime(.init()).ok.body.json
        #expect(month.enabled && month.month == LocalDate(Date(), in: Self.seoul).monthString)
        #expect(month.as_of == transport.startedAt && month.daily_cap_hours == 12)
        let other = try await demo.getLogtime(.init(query: .init(month: "2020-01"))).ok.body.json
        #expect(other.enabled && other.days.isEmpty)
        let range = HomeStore.examRange(now: Self.now, timeZone: Self.seoul)
        let exams = try await demo.listExams(.init(query: .init(from: range.lowerBound, to: range.upperBound))).ok
            .body.json
        #expect(exams.enabled && exams.as_of == transport.startedAt)
        #expect(!exams.items.isEmpty)
        #expect(exams.items.allSatisfy { $0.end_at > range.lowerBound && $0.begin_at < range.upperBound })
        #expect(
            exams.items.allSatisfy { !$0.conflicts.isEmpty && !$0.open_slot_windows.isEmpty },
            "the Friday class and slot are in every week")
        // The exam the fake server's notifications point at is next week's: ahead of now, in the Home tab's range.
        let next = try #require(exams.items.first { $0.id == transport.notificationExam })
        #expect(next.begin_at > Self.now)
        let badRange = try await student.listExams(.init(query: .init(from: range.upperBound, to: range.lowerBound)))
        #expect(APIFailure(try badRange.badRequest.body.json) == .validation([:]))
    }
}
