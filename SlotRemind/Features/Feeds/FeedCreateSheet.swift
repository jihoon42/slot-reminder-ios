import SwiftUI
import UIKit

/// The sheet that makes a feed (docs/app-ios.md §4): four switches for what it carries — evaluations and open
/// slots to begin with — then "Create", and the sheet becomes the one place the feed's URL is ever shown: copy it,
/// or hand it to the Calendar app as a `webcal` link, which asks before it subscribes. Closing asks once more, as
/// the URL cannot be seen again.
struct FeedCreateSheet: View {
    @Environment(FeedStore.self) private var feeds
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    @State private var input = FeedInput()
    @State private var isBusy = false
    @State private var failure: APIFailure?
    /// The feed once the server has made it: the URL screen is up.
    @State private var created: FeedCreated?
    @State private var isConfirmingClose = false
    @State private var didCopy = false

    var body: some View {
        NavigationStack {
            if let created {
                FeedURLContent(created: created, didCopy: didCopy, onCopy: copy, onSubscribe: subscribe)
                    .navigationTitle(Text("Feed URL", comment: "Feed URL screen: title, and the header over the URL"))
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                isConfirmingClose = true
                            } label: {
                                Text("Done", comment: "Detail sheet: close it")
                            }
                            .accessibilityIdentifier("feed.url.done")
                        }
                    }
                    .confirmationDialog(
                        Text("Close without the URL?", comment: "Feed URL screen: asked before it closes"),
                        isPresented: $isConfirmingClose, titleVisibility: .visible
                    ) {
                        Button(role: .destructive) {
                            dismiss()
                        } label: {
                            Text("Close", comment: "Feed URL screen: confirm closing; the URL is gone then")
                        }
                        .accessibilityIdentifier("feed.url.close")
                    } message: {
                        Text(
                            "You will not see this URL again. You can make another feed any time.",
                            comment: "Feed URL screen, close confirmation")
                    }
            } else {
                FeedCreateForm(input: $input, failure: failure)
                    .disabled(isBusy)
                    .navigationTitle(
                        Text("Create feed", comment: "Feeds: the button that makes a feed, and the sheet's title")
                    )
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button {
                                dismiss()
                            } label: {
                                Text("Cancel", comment: "Button: close without doing anything")
                            }
                            .disabled(isBusy)
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            if isBusy {
                                ProgressView()
                            } else {
                                Button(action: create) {
                                    Text("Create", comment: "Feed sheet: sends the new feed to the server")
                                }
                                .disabled(!input.includesSomething)
                                .accessibilityIdentifier("feed.create")
                            }
                        }
                    }
            }
        }
        // The URL cannot come back: no swipe closes the sheet without the question.
        .interactiveDismissDisabled(created != nil || isBusy)
    }

    private func create() {
        isBusy = true
        failure = nil
        Task {
            let result = await feeds.create(input)
            isBusy = false
            switch result {
            case .success(let made):
                created = made
            case .failure(let failed):
                failure = failed
            }
        }
    }

    private func copy() {
        guard let created else { return }
        UIPasteboard.general.url = created.url
        didCopy = true
    }

    /// `webcal://…`: iOS opens the Calendar app, which asks whether to subscribe.
    private func subscribe() {
        guard let created, let link = FeedLinks.webcal(from: created.url) else { return }
        openURL(link)
    }
}

/// The four switches, and the line that says why the server refused.
struct FeedCreateForm: View {
    @Binding var input: FeedInput
    var failure: APIFailure?

    var body: some View {
        Form {
            Section {
                Toggle(isOn: $input.includeEvaluations) {
                    Text("Evaluations", comment: "Feed source: the user's evaluations")
                }
                .accessibilityIdentifier("feed.includeEvaluations")
                Toggle(isOn: $input.includeSlots) {
                    Text("Open slots", comment: "Feed source: the user's open, unbooked slot windows")
                }
                .accessibilityIdentifier("feed.includeSlots")
                Toggle(isOn: $input.includeTimetable) {
                    Text("Classes", comment: "Feed source: the classes of the user's timetables")
                }
                .accessibilityIdentifier("feed.includeTimetable")
                Toggle(isOn: $input.includePersonal) {
                    Text("Events", comment: "Feed source: the user's personal events")
                }
                .accessibilityIdentifier("feed.includePersonal")
            } header: {
                Text("Include", comment: "Feed sheet: header over the switches for what the feed carries")
            } footer: {
                VStack(alignment: .leading, spacing: 4) {
                    Text(
                        "Open slots appear as free time, not as appointments. The feed covers the last 30 and the next 90 days.",
                        comment: "Feed sheet: footer under the switches")
                    if let failure {
                        IssueLine(message: Self.message(for: failure))
                    }
                }
            }
        }
    }

    /// What the server's answers mean here: no public address for feeds, too many feeds, or the usual.
    static func message(for failure: APIFailure) -> String {
        switch failure {
        case .serviceUnavailable:
            String(
                localized: "This server does not provide calendar feeds.",
                comment: "Feed sheet: the server answered 503 — it has no public address for feed URLs")
        case .validation(let details) where details["feeds"] != nil:
            String(
                localized: "You already have 20 feeds. Revoke one first.",
                comment: "Feed sheet: the server's limit on active feeds")
        default:
            failure.message
        }
    }
}

/// The URL, shown once, with the two things to do with it.
struct FeedURLContent: View {
    let created: FeedCreated
    var didCopy = false
    var onCopy: () -> Void = {}
    var onSubscribe: () -> Void = {}

    var body: some View {
        List {
            Section {
                Text(verbatim: created.url.absoluteString)
                    .font(.footnote)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("feed.url")
            } header: {
                Text("Feed URL", comment: "Feed URL screen: title, and the header over the URL")
            } footer: {
                Text(
                    "Shown only once: the server keeps no copy. Anyone with this URL can read the calendar — revoke the feed if it gets out.",
                    comment: "Feed URL screen: footer under the URL")
            }
            Section {
                Button(action: onCopy) {
                    Label {
                        if didCopy {
                            Text("Copied", comment: "Feed URL screen: the copy button after the URL was copied")
                        } else {
                            Text("Copy URL", comment: "Feed URL screen: copies the URL to the clipboard")
                        }
                    } icon: {
                        Image(systemName: didCopy ? "checkmark" : "doc.on.doc")
                    }
                }
                .accessibilityIdentifier("feed.url.copy")
                Button(action: onSubscribe) {
                    Label {
                        Text(
                            "Subscribe in Calendar",
                            comment: "Feed URL screen: opens the URL as webcal in the Calendar app")
                    } icon: {
                        Image(systemName: "calendar.badge.plus")
                    }
                }
                .accessibilityIdentifier("feed.url.subscribe")
            } footer: {
                Text(
                    "Calendar asks before it subscribes. To use another calendar app, copy the URL and add it there as a subscription.",
                    comment: "Feed URL screen: footer under the two buttons")
            }
        }
    }
}
