import SwiftUI

/// The rest of an open slot window under the sheet's summary (docs/app-ios.md §4): the 15-minute slots it is made
/// of, what it overlaps, and the intra's slots page — the only place a slot can be opened or closed, which one line
/// says.
struct SlotWindowDetailView: View {
    let window: SlotWindow
    var timeZone: TimeZone = .current

    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            LabeledContent {
                Text(verbatim: DetailText.chunks(window.chunkCount, locale: locale))
            } label: {
                Text("Slots", comment: "Slot window detail row: the 15-minute slots the open window is made of")
            }
        }
        DetailConflictsSection(conflicts: window.conflicts, timeZone: timeZone)
        Section {
            if let url = IntraLinks.slots {
                IntraLinkRow(
                    url: url,
                    title: Text(
                        "Open slots page on Intra",
                        comment: "Slot window detail: opens the slots page of the 42 intra in the browser"))
            }
        } footer: {
            Text(
                "Slots are opened and closed on the Intra. This app only shows them.",
                comment: "Slot window detail: one line saying the app cannot change slots")
        }
    }
}
