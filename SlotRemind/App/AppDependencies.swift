import APIClient
import Foundation
import OpenAPIRuntime
import SwiftUI

/// Wires the live services together: the server from `API_BASE_URL` (with the middlewares of `APIClientFactory`),
/// the Keychain, `UserDefaults`, the agenda cache in Application Support, the widget's snapshot in the app group,
/// APNs and the notification permission. Under `-uiTesting` (Debug only) everything is in memory or in a throwaway
/// folder, `UITestTransport` plays the server, the permission and the token are faked, so that no system dialog
/// comes up, and WidgetKit is not told anything.
@MainActor
enum AppDependencies {
    /// What the screens read from the environment: the stores, which talk to the same `Client`, the router that
    /// resolves deep links, the push coordinator, and the banners the user put away, which outlive a logout.
    struct Stores {
        let session: SessionStore
        let agenda: AgendaStore
        let timetables: TimetableStore
        let events: EventStore
        let settings: SettingsStore
        let feeds: FeedStore
        let notifications: NotificationHistoryStore
        let home: HomeStore
        let router: Router
        let push: PushCoordinator
        let banners: BannerDismissals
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
            onUnauthorized: { await vault.markExpired(token: $0) }
        )
        let registrar = PushRegistrar(client: client, installID: vault.installID)
        let session = SessionStore(
            vault: vault,
            client: client,
            profiles: UserProfileCache(defaults: .standard),
            loginURL: LoginLink.start(baseURL: baseURL),
            pushRegistrar: registrar,
            sessionClient: { token in
                APIClientFactory.make(baseURL: baseURL, token: { token }, onUnauthorized: { _ in })
            }
        )
        // nil when this build is not entitled to the app group (docs/app-ios.md §10): the widget then stays signed out.
        let agenda = AgendaStore(
            client: client, cache: try AgendaCache.inApplicationSupport(), widget: WidgetSnapshotStore.inAppGroup())
        let push = PushCoordinator(
            registrar: registrar, permissions: SystemNotificationPermissions(), defaults: .standard,
            remoteRegistration: { UIApplication.shared.registerForRemoteNotifications() })
        return Stores(session: session, agenda: agenda, client: client, push: push)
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
                // As an earlier 42 login left things: the session in the secret store, the profile in the defaults.
                let credentials = SessionVault.Credentials(
                    token: UITestTransport.sessionToken, expiresAt: UITestTransport.sessionExpiry)
                try? secrets.write(SessionVault.encoded(credentials), key: SessionVault.sessionKey)
                profiles.save(User(transport.student))
            }
            let vault = SessionVault(secrets: secrets)
            // The app's client signs out on a 401; the one a replaced session is revoked with does not.
            let makeClient: @Sendable (_ token: @escaping AuthMiddleware.TokenProvider, _ signsOut: Bool) -> Client = {
                token, signsOut in
                Client(
                    serverURL: baseURL,
                    configuration: APIClientFactory.configuration,
                    transport: transport,
                    middlewares: [
                        AuthMiddleware(
                            token: token,
                            onUnauthorized: { token in
                                if signsOut {
                                    await vault.markExpired(token: token)
                                }
                            }),
                        UnknownKindMiddleware(),
                    ]
                )
            }
            let client = makeClient({ await vault.token }, true)
            let registrar = PushRegistrar(client: client, installID: vault.installID)
            let session = SessionStore(
                vault: vault,
                client: client,
                profiles: profiles,
                loginURL: LoginLink.start(baseURL: baseURL),
                pushRegistrar: registrar,
                sessionClient: { token in makeClient({ token }, false) }
            )
            let cacheRoot = FileManager.default.temporaryDirectory.appending(
                path: "agenda-uitesting-\(UUID().uuidString)")
            // The widget's snapshot goes to the same throwaway folder and WidgetKit is not told: nothing of a test
            // run reaches the home screen.
            let widget = WidgetSnapshotStore(
                directory: cacheRoot.appending(path: "widget", directoryHint: .isDirectory), reload: {})
            let agenda = AgendaStore(client: client, cache: AgendaCache(root: cacheRoot), widget: widget)
            // The permission is faked — the system's dialog cannot be answered from a test — and so is APNs: the
            // token comes at once, so the fake server sees a registration with a token and its gateway.
            // The offer to turn notifications on is made only when asked for, so that screenshots are not covered.
            defaults.set(!options.showsPushPrompt, forKey: PushCoordinator.askedKey)
            let push = PushCoordinator(
                registrar: registrar, permissions: FakeNotificationPermissions(), defaults: defaults,
                remoteRegistration: { [weak registrar] in
                    guard let registrar else { return }
                    Task { await registrar.tokenReceived(UITestTransport.pushToken) }
                })
            // `-uiTestOpenPush <kind>`: as if a notification of that kind had started the app.
            if let kind = options.openPush, let notice = transport.pushNotice(kind: kind) {
                push.opened(notice)
            }
            return Stores(session: session, agenda: agenda, client: client, push: push)
        }

        /// For previews that only need a session.
        static func makeUITestingSessionStore() -> SessionStore {
            makeUITesting().session
        }
    #endif
}

extension AppDependencies.Stores {
    /// The stores that need nothing but the client and the agenda, built around a session, an agenda store and
    /// the push coordinator.
    @MainActor
    init(session: SessionStore, agenda: AgendaStore, client: Client, push: PushCoordinator) {
        let home = HomeStore(client: client)
        self.init(
            session: session, agenda: agenda, timetables: TimetableStore(client: client, agenda: agenda),
            events: EventStore(client: client, agenda: agenda), settings: SettingsStore(client: client),
            feeds: FeedStore(client: client), notifications: NotificationHistoryStore(client: client), home: home,
            router: Router(client: client, agenda: agenda, examsOnHand: { [home] in home.examsOnHand }), push: push,
            banners: BannerDismissals())
    }
}

extension View {
    /// Puts everything the screens read from the environment there at once.
    func environment(stores: AppDependencies.Stores) -> some View {
        environment(stores.session)
            .environment(stores.agenda)
            .environment(stores.timetables)
            .environment(stores.events)
            .environment(stores.settings)
            .environment(stores.feeds)
            .environment(stores.notifications)
            .environment(stores.home)
            .environment(stores.router)
            .environment(stores.push)
            .environment(stores.banners)
    }
}
