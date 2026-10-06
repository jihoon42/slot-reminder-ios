import APIClient
import Foundation
import OpenAPIRuntime

/// Wires the live services together: the server from `API_BASE_URL`, the Keychain, `UserDefaults`, the agenda
/// cache in Application Support. Under `-uiTesting` (Debug only) everything is in memory or in a throwaway
/// folder and `UITestTransport` plays the server.
@MainActor
enum AppDependencies {
    /// The two observable stores the screens read; both talk to the same `Client`.
    struct Stores {
        let session: SessionStore
        let agenda: AgendaStore
    }

    static func make() throws -> Stores {
        #if DEBUG
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-uiTesting") {
                return makeUITesting(options: UITestOptions(arguments: arguments))
            }
        #endif
        let baseURL = try AppConfiguration.apiBaseURL
        let vault = SessionVault(secrets: KeychainStore(service: Bundle.main.bundleIdentifier ?? "com.slotremind.app"))
        let client = APIClientFactory.make(
            baseURL: baseURL,
            token: { await vault.token },
            onUnauthorized: { await vault.markExpired() }
        )
        let session = SessionStore(
            vault: vault,
            client: client,
            profiles: UserProfileCache(defaults: .standard),
            loginURL: LoginLink.start(baseURL: baseURL)
        )
        let agenda = AgendaStore(client: client, cache: try AgendaCache.inApplicationSupport())
        return Stores(session: session, agenda: agenda)
    }

    #if DEBUG
        /// Nothing persists and nothing leaves the process. Previews use it too.
        static func makeUITesting(options: UITestOptions = UITestOptions()) -> Stores {
            let suite = "com.slotremind.app.uitesting"
            let defaults = UserDefaults(suiteName: suite) ?? .standard
            defaults.removePersistentDomain(forName: suite)
            let baseURL = URL(string: "https://uitest.invalid/v1") ?? URL(filePath: "/")
            let transport = UITestTransport(options: options)
            let secrets = InMemorySecretStore()
            let profiles = UserProfileCache(defaults: defaults)
            if options.startsSignedIn {
                // As an earlier login left things: the session in the secret store, the profile in the defaults.
                let credentials = SessionVault.Credentials(
                    token: UITestTransport.sessionToken, expiresAt: UITestTransport.sessionExpiry)
                try? secrets.write(SessionVault.encoded(credentials), key: SessionVault.sessionKey)
                profiles.save(User(transport.user))
            }
            let vault = SessionVault(secrets: secrets)
            let client = Client(
                serverURL: baseURL,
                configuration: APIClientFactory.configuration,
                transport: transport,
                middlewares: [
                    AuthMiddleware(token: { await vault.token }, onUnauthorized: { await vault.markExpired() })
                ]
            )
            let session = SessionStore(
                vault: vault,
                client: client,
                profiles: profiles,
                loginURL: LoginLink.start(baseURL: baseURL)
            )
            let cacheRoot = FileManager.default.temporaryDirectory.appending(
                path: "agenda-uitesting-\(UUID().uuidString)")
            let agenda = AgendaStore(client: client, cache: AgendaCache(root: cacheRoot))
            return Stores(session: session, agenda: agenda)
        }

        /// For previews that only need a session.
        static func makeUITestingSessionStore() -> SessionStore {
            makeUITesting().session
        }
    #endif
}
