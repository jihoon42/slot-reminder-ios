import Foundation
import Testing
import os

@testable import SlotRemind

/// The snapshot's file (docs/app-ios.md §4 "위젯"): written and read back exactly, WidgetKit told once per change
/// of content, a stale write dropped, the file gone with a logout.
@Suite("WidgetSnapshotStore")
struct WidgetSnapshotStoreTests {
    final class TemporaryRoot {
        let url = FileManager.default.temporaryDirectory.appending(
            path: "WidgetSnapshotStoreTests-\(UUID().uuidString)")

        deinit {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Wednesday 2026-10-07 12:00 KST.
    static let now = Date(timeIntervalSince1970: 1_791_342_000)

    /// A snapshot with one evaluation per id, each at a fractional second so that the round trip is tested exactly.
    static func snapshot(refreshedAt: Date, evaluations ids: [Int64]) -> WidgetSnapshot {
        var evaluations: [WidgetSnapshot.Evaluation] = []
        for id in ids {
            let offset: TimeInterval = TimeInterval(id) * 3600.5
            let isEven: Bool = id % 2 == 0
            evaluations.append(
                WidgetSnapshot.Evaluation(
                    id: id, projectName: "Project \(id)", role: .corrected, beginAt: now.addingTimeInterval(offset),
                    endAt: now.addingTimeInterval(7200), hasConflict: isEven))
        }
        let window = WidgetSnapshot.SlotWindow(beginAt: now, endAt: now.addingTimeInterval(900.25))
        return WidgetSnapshot(refreshedAt: refreshedAt, evaluations: evaluations, slotWindows: [window])
    }

    static func store(in root: TemporaryRoot, reloads: OSAllocatedUnfairLock<Int>) -> WidgetSnapshotStore {
        WidgetSnapshotStore(directory: root.url, reload: { reloads.withLock { $0 += 1 } })
    }

    @Test("writes, reads back to the fraction of a second, and asks for the timelines once per change of content")
    func writeReadClear() async throws {
        let root = TemporaryRoot()
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let store = Self.store(in: root, reloads: reloads)
        #expect(store.read() == nil)

        let first = Self.snapshot(refreshedAt: Self.now, evaluations: [1])
        try await store.write(first)
        #expect(store.read() == first)
        #expect(store.fileURL.lastPathComponent == "snapshot-v1.json")
        #expect(reloads.withLock { $0 } == 1)

        // The same content two minutes later: the file says when, WidgetKit is left alone.
        let refreshed = Self.snapshot(refreshedAt: Self.now.addingTimeInterval(120), evaluations: [1])
        try await store.write(refreshed)
        #expect(store.read() == refreshed)
        #expect(reloads.withLock { $0 } == 1)

        // Other content: told.
        let changed = Self.snapshot(refreshedAt: Self.now.addingTimeInterval(240), evaluations: [1, 2])
        try await store.write(changed)
        #expect(store.read() == changed)
        #expect(reloads.withLock { $0 } == 2)

        // A read that ended out of order, from before the last one: dropped.
        try await store.write(Self.snapshot(refreshedAt: Self.now.addingTimeInterval(180), evaluations: []))
        #expect(store.read() == changed)
        #expect(reloads.withLock { $0 } == 2)

        try await store.clear()
        #expect(store.read() == nil)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path()))
        #expect(reloads.withLock { $0 } == 3)
        try await store.clear()
        #expect(reloads.withLock { $0 } == 3, "nothing to remove, nothing to tell")
    }

    @Test("a new store over the file of an earlier run tells WidgetKit only when the content differs")
    func acrossLaunches() async throws {
        let root = TemporaryRoot()
        let earlier = OSAllocatedUnfairLock(initialState: 0)
        try await Self.store(in: root, reloads: earlier).write(Self.snapshot(refreshedAt: Self.now, evaluations: [1]))
        #expect(earlier.withLock { $0 } == 1)

        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let store = Self.store(in: root, reloads: reloads)
        try await store.write(Self.snapshot(refreshedAt: Self.now.addingTimeInterval(60), evaluations: [1]))
        #expect(reloads.withLock { $0 } == 0, "what was on disk drew the same")
        try await store.write(Self.snapshot(refreshedAt: Self.now.addingTimeInterval(120), evaluations: [2]))
        #expect(reloads.withLock { $0 } == 1)
        try await store.write(Self.snapshot(refreshedAt: Self.now.addingTimeInterval(30), evaluations: [3]))
        #expect(store.read()?.evaluations.map(\.id) == [2], "older than the file: dropped")
    }

    @Test("an unreadable file is no snapshot, and the next write replaces it")
    func corruptFile() async throws {
        let root = TemporaryRoot()
        let reloads = OSAllocatedUnfairLock(initialState: 0)
        let store = Self.store(in: root, reloads: reloads)
        try FileManager.default.createDirectory(at: root.url, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: store.fileURL)
        #expect(store.read() == nil)
        let snapshot = Self.snapshot(refreshedAt: Self.now, evaluations: [])
        try await store.write(snapshot)
        #expect(store.read() == snapshot)
        #expect(reloads.withLock { $0 } == 1)
    }

    @Test("the app group store, where this build has the group, keeps the file in the widget folder")
    func appGroup() {
        guard let store = WidgetSnapshotStore.inAppGroup() else { return }
        #expect(store.fileURL.lastPathComponent == WidgetSnapshotStore.fileName)
        #expect(store.fileURL.deletingLastPathComponent().lastPathComponent == "widget")
    }
}
