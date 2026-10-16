import Foundation
import WidgetKit

/// The snapshot's file in the app group container (docs/app-ios.md §4 "위젯"). The app writes it after every
/// agenda read and removes it at a logout; the widget reads it. A write tells WidgetKit to ask for the timelines
/// again — only when what the widget would draw has changed, so that the reloads the system allows a widget in a
/// day are not spent on refreshes that change nothing.
actor WidgetSnapshotStore {
    /// The app group the app and the widget share. It has to be turned on for both targets in Xcode's Signing &
    /// Capabilities before a device build (README "실기기").
    static let appGroup = "group.com.slotremind.app"
    static let fileName = "snapshot-v\(WidgetSnapshot.formatVersion).json"

    nonisolated let fileURL: URL
    private let reload: @Sendable () -> Void
    /// What the last write left on disk, so that a write with the same content asks for no reload.
    private var lastWritten: WidgetSnapshot?

    /// - Parameters:
    ///   - directory: where the file lives; the app group's `widget` folder in the app, a temporary one in tests.
    ///   - reload: how WidgetKit is told; `WidgetCenter` in the app, a counter in tests, nothing under `-uiTesting`.
    init(directory: URL, reload: @escaping @Sendable () -> Void = WidgetSnapshotStore.reloadTimelines) {
        fileURL = directory.appending(path: Self.fileName)
        self.reload = reload
    }

    /// The store in the app group container, or nil when this build is not entitled to the group — a device build
    /// signed without the capability (docs/app-ios.md §10): the app then writes nothing and the widget shows the
    /// signed-out state.
    static func inAppGroup(fileManager: FileManager = .default) -> WidgetSnapshotStore? {
        guard let container = fileManager.containerURL(forSecurityApplicationGroupIdentifier: appGroup) else {
            return nil
        }
        return WidgetSnapshotStore(directory: container.appending(path: "widget", directoryHint: .isDirectory))
    }

    /// Asks WidgetKit for this widget's timelines again.
    static func reloadTimelines() {
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
    }

    /// Writes `snapshot` and, when it draws differently from what was on disk, asks for the timelines again. A
    /// snapshot from an earlier read than the last one written is dropped: two refreshes may end out of order.
    func write(_ snapshot: WidgetSnapshot) throws {
        let previous = lastWritten ?? read()
        if let previous, previous.refreshedAt > snapshot.refreshedAt { return }
        let changed = previous.map { !$0.hasSameContent(as: snapshot) } ?? true
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Self.encoder.encode(snapshot).write(
            to: fileURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        lastWritten = snapshot
        if changed {
            reload()
        }
    }

    /// Removes the snapshot (a logout, the account's deletion): the widget shows the signed-out state. Nothing
    /// happens when there is none.
    func clear() throws {
        lastWritten = nil
        guard FileManager.default.fileExists(atPath: fileURL.path()) else { return }
        try FileManager.default.removeItem(at: fileURL)
        reload()
    }

    /// The snapshot on disk, or nil when there is none or it cannot be read. What the widget's provider calls.
    nonisolated func read() -> WidgetSnapshot? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        return try? Self.decoder.decode(WidgetSnapshot.self, from: data)
    }

    /// Epoch seconds keep the server's instants exact, as the agenda cache does.
    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
