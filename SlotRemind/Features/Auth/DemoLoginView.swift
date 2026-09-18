import SwiftUI

/// The reviewer (demo) login sheet: one access code from the App Store review notes (docs/app-ios.md §4).
struct DemoLoginView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var message: String?

    private var trimmedCode: String { code.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isBusy: Bool { session.state == .authenticating }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(text: $code) {
                        Text("Access code", comment: "Reviewer login: text field label")
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.go)
                    .onSubmit(logIn)
                    .accessibilityIdentifier("reviewerAccessCode")
                } footer: {
                    Text(
                        "For App Store review only: the access code from the review notes opens a demo account with sample data.",
                        comment: "Reviewer login: explanation under the field"
                    )
                }
                if let message {
                    Section {
                        Text(message)
                    }
                }
            }
            .navigationTitle(Text("Reviewer login", comment: "Login screen: small button for App Store reviewers"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text("Cancel", comment: "Button: close without doing anything")
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: logIn) {
                        Text("Log in", comment: "Reviewer login: submit button")
                    }
                    .disabled(trimmedCode.isEmpty || isBusy)
                }
            }
            .interactiveDismissDisabled(isBusy)
        }
    }

    private func logIn() {
        let code = trimmedCode
        guard !code.isEmpty, !isBusy else { return }
        message = nil
        Task {
            await session.logInDemo(code: code)
            if case .signedOut(let reason?) = session.state {
                message = reason.message
            }
        }
    }
}

#if DEBUG
    #Preview {
        DemoLoginView()
            .environment(AppDependencies.makeUITestingSessionStore())
    }
#endif
