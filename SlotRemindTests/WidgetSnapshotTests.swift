import Foundation
import Testing

@testable import SlotRemind

/// The widget's snapshot (docs/app-ios.md §4 "위젯") as tables: what of the agenda goes in, what remains of a
/// window at a moment, and what counts as the same content.
@Suite("WidgetSnapshot")
struct WidgetSnapshotTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    /// Wednesday 2026-10-07 12:00 KST.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    /// `minutes` after `now`.
    static func at(_ minutes: Int) -> Date {
        now.addingTimeInterval(TimeInterval(minutes) * 60)
    }

    static func evaluation(
        _ id: Int64, from start: Int, to end: Int, status: Evaluation.Status = .scheduled,
        project: String? = "Philosophers", role: Evaluation.Role = .corrector, conflicts: [ConflictRef] = []
    ) -> AgendaItem {
        .evaluation(
            Evaluation(
                id: id, role: role, status: status, beginAt: at(start), endAt: at(end),
                durationSeconds: (end - start) * 60,
                project: project.map { Evaluation.Project(id: 1334, name: $0, slug: "42cursus-philosophers") },
                team: .init(id: 1, name: nil), correctorLogin: nil, correctedLogins: [], finalMark: nil,
                flagName: nil, filledAt: nil, cancelledAt: nil, conflicts: conflicts
            )
        )
    }

    static func window(from start: Int, to end: Int) -> AgendaItem {
        .slotWindow(SlotWindow(beginAt: at(start), endAt: at(end), chunkCount: (end - start) / 15, conflicts: []))
    }

    static let dentist = ConflictRef(kind: .event, id: 1, title: "Dentist", startsAt: at(-10), endsAt: at(20))

    @Test("the scheduled evaluations that have not ended go in by start; the rest of the agenda does not")
    func evaluations() {
        let items: [AgendaItem] = [
            Self.evaluation(1, from: -60, to: -30),
            Self.evaluation(2, from: 180, to: 210),
            Self.evaluation(3, from: -10, to: 20, conflicts: [Self.dentist]),
            Self.evaluation(4, from: 60, to: 90, status: .cancelled),
            Self.evaluation(5, from: 120, to: 150, status: .completed),
            Self.evaluation(6, from: 60, to: 90, project: nil, role: .corrected),
            WeekLayoutTests.classItem(7, Self.at(0), Self.at(60)),
            WeekLayoutTests.eventItem(8, Self.at(0), Self.at(60)),
        ]
        let snapshot = WidgetSnapshot(items: items, now: Self.now)
        #expect(snapshot.refreshedAt == Self.now)
        #expect(
            snapshot.evaluations.map(\.id) == [3, 6, 2],
            "under way first, then by start; over, cancelled and completed left out")
        let underWay = WidgetSnapshot.Evaluation(
            id: 3, projectName: "Philosophers", role: .corrector, beginAt: Self.at(-10), endAt: Self.at(20),
            hasConflict: true)
        #expect(snapshot.evaluations[0] == underWay)
        #expect(snapshot.evaluations[1].projectName == nil)
        #expect(snapshot.evaluations[1].role == .corrected)
        #expect(!snapshot.evaluations[1].hasConflict)
        #expect(snapshot.slotWindows.isEmpty)
    }

    @Test("the open windows that have not ended and begin within two days go in whole, by start")
    func windows() {
        let twoDays = 48 * 60
        let items: [AgendaItem] = [
            Self.window(from: -120, to: -60),
            Self.window(from: twoDays + 15, to: twoDays + 60),
            Self.window(from: twoDays - 60, to: twoDays + 60),
            Self.window(from: -30, to: 30),
            Self.window(from: 60, to: 120),
        ]
        let snapshot = WidgetSnapshot(items: items, now: Self.now)
        let expected: [WidgetSnapshot.SlotWindow] = [
            WidgetSnapshot.SlotWindow(beginAt: Self.at(-30), endAt: Self.at(30)),
            WidgetSnapshot.SlotWindow(beginAt: Self.at(60), endAt: Self.at(120)),
            WidgetSnapshot.SlotWindow(beginAt: Self.at(twoDays - 60), endAt: Self.at(twoDays + 60)),
        ]
        #expect(snapshot.slotWindows == expected)
        #expect(snapshot.evaluations.isEmpty)
    }

    @Test("at most twenty evaluations, the nearest ones")
    func limit() {
        // Twenty-five evaluations an hour apart, given in reverse so that the order is the snapshot's doing.
        var items: [AgendaItem] = []
        for ordinal in stride(from: 24, through: 0, by: -1) {
            let start = ordinal * 60
            items.append(Self.evaluation(Int64(ordinal), from: start, to: start + 30))
        }
        let snapshot = WidgetSnapshot(items: items, now: Self.now)
        #expect(snapshot.evaluations.count == WidgetSnapshot.evaluationLimit)
        var expected: [Int64] = []
        for id in 0..<20 {
            expected.append(Int64(id))
        }
        let ids: [Int64] = snapshot.evaluations.map { $0.id }
        #expect(ids == expected)
    }

    /// (window start, window end, the moment, what remains — nil for nothing), minutes after noon.
    static let remainingTable: [(Int, Int, Int, (Int, Int)?)] = [
        (60, 120, 0, (60, 120)),
        (-30, 30, 0, (0, 30)),
        (-30, 30, 7, (15, 30)),
        (-30, 30, 15, (15, 30)),
        (-30, 30, 16, nil),
        (-30, 30, 30, nil),
        (-30, 10, 7, nil),
        (-60, -30, 0, nil),
    ]

    @Test(
        "what remains of a window at a moment: from the quarter hour at or after it, nothing once it ends by then",
        arguments: remainingTable)
    func remaining(start: Int, end: Int, moment: Int, expected: (Int, Int)?) {
        let window = WidgetSnapshot.SlotWindow(beginAt: Self.at(start), endAt: Self.at(end))
        let cut = window.remaining(after: Self.at(moment), in: Self.seoul)
        #expect(cut == expected.map { WidgetSnapshot.SlotWindow(beginAt: Self.at($0.0), endAt: Self.at($0.1)) })
    }

    @Test("the same content is the same content whenever it was read")
    func sameContent() {
        let items = [Self.evaluation(2, from: 180, to: 210), Self.window(from: 60, to: 120)]
        let first = WidgetSnapshot(items: items, now: Self.now)
        let later = WidgetSnapshot(items: items, now: Self.at(5))
        #expect(first != later)
        #expect(first.hasSameContent(as: later))
        #expect(!first.hasSameContent(as: WidgetSnapshot(items: items.dropLast(), now: Self.now)))
    }
}
