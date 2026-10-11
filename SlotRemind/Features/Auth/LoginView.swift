import AuthenticationServices
import SwiftUI

/// docs/app-ios.md §4: the app name, one line about the app, "Log in with 42" and a small reviewer login.
/// The extra footnote explains the 42 consent page, as the server design (§5.1) asks for.
struct LoginView: View {
    @Environment(SessionStore.self) private var session
    @Environment(\.webAuthenticationSession) private var browser
    @State private var isPresentingReviewerLogin = false

    private var isBusy: Bool { session.state == .authenticating }

    private var message: String? {
        if case .signedOut(let reason?) = session.state {
            return reason.message
        }
        return nil
    }

    var body: some View {
        VStack(spacing: 16) {
            Spacer()
            Text(verbatim: "Telecadeta")
                .font(.largeTitle.weight(.bold))
            Text(
                "Your 42 evaluations and slots, next to your timetable.",
                comment: "Login screen: one-line app description"
            )
            .multilineTextAlignment(.center)
            .foregroundStyle(.secondary)
            Spacer()
            if let message {
                Text(message)
                    .font(.footnote)
                    .multilineTextAlignment(.center)
            }
            Button {
                Task { await logInWith42() }
            } label: {
                Text("Log in with 42", comment: "Login screen: primary button")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isBusy)
            Text(
                "42 asks for permission to read your slots. This app never creates or deletes them.",
                comment: "Login screen: why the 42 consent page mentions slots"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            Button {
                isPresentingReviewerLogin = true
            } label: {
                Text("Reviewer login", comment: "Login screen: small button for App Store reviewers")
            }
            .font(.footnote)
            .disabled(isBusy)
            .padding(.top, 8)
        }
        .padding()
        .overlay {
            if isBusy {
                ProgressView()
            }
        }
        .sheet(isPresented: $isPresentingReviewerLogin) {
            DemoLoginView()
        }
    }

    private func logInWith42() async {
        await session.logInWith42 { url in
            try await browser.authenticate(using: url, callbackURLScheme: LoginLink.scheme)
        }
    }
}

#if DEBUG
    #Preview {
        LoginView()
            .environment(AppDependencies.makeUITestingSessionStore())
    }
#endif
