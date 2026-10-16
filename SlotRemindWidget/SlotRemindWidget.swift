import SwiftUI
import WidgetKit

/// The small home-screen widget (docs/app-ios.md §4 "위젯", design.md §6): the next evaluation, or the slots left
/// open, or that nobody is signed in — drawn from the snapshot the app leaves in the app group, never from the
/// network. A tap opens the Week tab at the day the widget shows (`WidgetLink`).
struct SlotRemindWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.widgetKind, provider: SnapshotProvider()) { entry in
            SlotRemindWidgetView(state: entry.state, now: entry.date)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName(
            Text("Next evaluation", comment: "Widget gallery name; widget header over the next evaluation")
        )
        .description(Text("Your next evaluation, or the slots you left open.", comment: "Widget gallery description"))
        .supportedFamilies([.systemSmall])
    }
}

extension WidgetTimeline.Entry: TimelineEntry {}

/// Hands WidgetKit the entries of `WidgetTimeline` for the snapshot on disk.
struct SnapshotProvider: TimelineProvider {
    typealias Entry = WidgetTimeline.Entry

    /// The redacted placeholder of the gallery and of the first draw: the shape of the evaluation state.
    func placeholder(in context: Context) -> Entry {
        Entry(date: Date(), state: WidgetSamples.evaluation())
    }

    /// The gallery shows the evaluation state; a widget on the home screen shows what the snapshot says now.
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview {
            completion(Entry(date: Date(), state: WidgetSamples.evaluation()))
            return
        }
        completion(Self.current(now: Date()))
    }

    /// The timeline from the snapshot: the next 24 hours, then WidgetKit asks again. Without a snapshot nothing
    /// changes until the app writes one and asks itself.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        let snapshot = Self.snapshot()
        let entries = WidgetTimeline.entries(snapshot: snapshot, now: Date(), timeZone: .current)
        completion(Timeline(entries: entries, policy: snapshot == nil ? .never : .atEnd))
    }

    /// The app's snapshot, or nil when there is none (nobody signed in) or the group container is not there.
    static func snapshot() -> WidgetSnapshot? {
        WidgetSnapshotStore.inAppGroup()?.read()
    }

    static func current(now: Date) -> Entry {
        Entry(date: now, state: WidgetTimeline.state(of: snapshot(), at: now, timeZone: .current))
    }
}
