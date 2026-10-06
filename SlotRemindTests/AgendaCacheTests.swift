import APIClient
import Foundation
import Testing

@testable import SlotRemind

@Suite("AgendaCache")
struct AgendaCacheTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt
    /// Monday 2026-10-05 00:00 KST.
    static let week = Date(timeIntervalSince1970: 1_791_126_000)

    final class TemporaryRoot {
        let url = FileManager.default.temporaryDirectory.appending(path: "AgendaCacheTests-\(UUID().uuidString)")

        deinit {
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func agenda(from: Date, to: Date, items: Int) -> Components.Schemas.Agenda {
        .init(
            from: from,
            to: to,
            generated_at: Date(timeIntervalSince1970: 1_791_342_000.5),
            last_sync_at: Date(timeIntervalSince1970: 1_791_341_700),
            items: (0..<items).map { index in
                .slot_window(
                    .init(
                        _type: .slot_window,
                        begin_at: from.addingTimeInterval(TimeInterval(index) * 3600),
                        end_at: from.addingTimeInterval(TimeInterval(index) * 3600 + 900),
                        chunk_count: 1,
                        conflicts: []
                    )
                )
            }
        )
    }

    @Test("round-trips a week, exact to the fraction of a second, per user")
    func roundTrip() async throws {
        let root = TemporaryRoot()
        let cache = AgendaCache(root: root.url)
        let week = TimeRules.weekRange(start: Self.week, in: Self.seoul)
        let agenda = Self.agenda(from: week.lowerBound, to: week.upperBound, items: 3)

        #expect(await cache.load(userID: 1, weekStart: Self.week, timeZone: Self.seoul) == nil)
        try await cache.save(agenda, userID: 1, weekStart: Self.week, timeZone: Self.seoul)
        #expect(await cache.load(userID: 1, weekStart: Self.week, timeZone: Self.seoul) == agenda)
        #expect(await cache.load(userID: 2, weekStart: Self.week, timeZone: Self.seoul) == nil, "another user")
        #expect(
            cache.fileURL(userID: 1, weekStart: Self.week, timeZone: Self.seoul).lastPathComponent == "2026-10-05.json")
    }

    @Test("a file whose range is not this week (the zone changed) is a miss")
    func rangeMismatch() async throws {
        let root = TemporaryRoot()
        let cache = AgendaCache(root: root.url)
        let seoulWeek = TimeRules.weekRange(start: Self.week, in: Self.seoul)
        try await cache.save(
            Self.agenda(from: seoulWeek.lowerBound, to: seoulWeek.upperBound, items: 1),
            userID: 1, weekStart: Self.week, timeZone: Self.seoul
        )
        // The same Monday in Paris is 7 hours later: a different instant, so a different week range.
        let parisWeek = TimeRules.weekStart(containing: Self.week.addingTimeInterval(8 * 3600), in: Self.paris)
        #expect(TimeRules.localDateKey(parisWeek, in: Self.paris) == "2026-10-05", "same file name")
        #expect(await cache.load(userID: 1, weekStart: parisWeek, timeZone: Self.paris) == nil)
    }

    @Test("an unreadable file is deleted and reported as a miss")
    func corruptFile() async throws {
        let root = TemporaryRoot()
        let cache = AgendaCache(root: root.url)
        let url = cache.fileURL(userID: 1, weekStart: Self.week, timeZone: Self.seoul)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: url)
        #expect(await cache.load(userID: 1, weekStart: Self.week, timeZone: Self.seoul) == nil)
        #expect(!FileManager.default.fileExists(atPath: url.path()))
    }

    @Test("pruning keeps the weeks around the current one and removes the rest")
    func prune() async throws {
        let root = TemporaryRoot()
        let cache = AgendaCache(root: root.url)
        for offset in [-10, -8, -1, 0, 3, 8, 9] {
            let start = TimeRules.weekStart(Self.week, offsetBy: offset, in: Self.seoul)
            let range = TimeRules.weekRange(start: start, in: Self.seoul)
            try await cache.save(
                Self.agenda(from: range.lowerBound, to: range.upperBound, items: 0),
                userID: 1, weekStart: start, timeZone: Self.seoul
            )
        }
        await cache.prune(userID: 1, around: Self.week, timeZone: Self.seoul)
        let remaining = try FileManager.default.contentsOfDirectory(atPath: cache.userFolder(1).path()).sorted()
        #expect(
            remaining == [
                "2026-08-10.json", "2026-09-28.json", "2026-10-05.json", "2026-10-26.json", "2026-11-30.json",
            ]
        )
    }

    @Test("removing a user deletes the folder and is a no-op when there is none")
    func removeAll() async throws {
        let root = TemporaryRoot()
        let cache = AgendaCache(root: root.url)
        let week = TimeRules.weekRange(start: Self.week, in: Self.seoul)
        try await cache.save(
            Self.agenda(from: week.lowerBound, to: week.upperBound, items: 1),
            userID: 1, weekStart: Self.week, timeZone: Self.seoul
        )
        try await cache.removeAll(userID: 1)
        #expect(!FileManager.default.fileExists(atPath: cache.userFolder(1).path()))
        #expect(await cache.load(userID: 1, weekStart: Self.week, timeZone: Self.seoul) == nil)
        try await cache.removeAll(userID: 1)
    }
}
