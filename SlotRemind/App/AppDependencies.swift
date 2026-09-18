import APIClient
import Foundation
import OpenAPIRuntime

/// Wires the live services together: the server from `API_BASE_URL`, the Keychain, `UserDefaults`.
/// Under `-uiTesting` (Debug only) everything is in memory and `UITestTransport` plays the server.
@MainActor
enum AppDependencies {
    static func makeSessionStore() throws -> SessionStore {
        #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
                return makeUITestingSessionStore()
            }
        #endif
        let baseURL = try AppConfiguration.apiBaseURL
        let vault = SessionVault(secrets: KeychainStore(service: Bundle.main.bundleIdentifier ?? "com.slotremind.app"))
        let client = APIClientFactory.make(
            baseURL: baseURL,
            token: { await vault.token },
            onUnauthorized: { await vault.markExpired() }
        )
        return SessionStore(
            vault: vault,
            client: client,
            profiles: UserProfileCache(defaults: .standard),
            loginURL: LoginLink.start(baseURL: baseURL)
        )
    }

    #if DEBUG
        /// Nothing persists and nothing leaves the process. Previews use it too.
        static func makeUITestingSessionStore() -> SessionStore {
            let suite = "com.slotremind.app.uitesting"
            let defaults = UserDefaults(suiteName: suite) ?? .standard
            defaults.removePersistentDomain(forName: suite)
            let baseURL = URL(string: "https://uitest.invalid/v1") ?? URL(filePath: "/")
            let vault = SessionVault(secrets: InMemorySecretStore())
            let client = Client(
                serverURL: baseURL,
                configuration: APIClientFactory.configuration,
                transport: UITestTransport(),
                middlewares: [
                    AuthMiddleware(token: { await vault.token }, onUnauthorized: { await vault.markExpired() })
                ]
            )
            return SessionStore(
                vault: vault,
                client: client,
                profiles: UserProfileCache(defaults: defaults),
                loginURL: LoginLink.start(baseURL: baseURL)
            )
        }
    #endif
}
