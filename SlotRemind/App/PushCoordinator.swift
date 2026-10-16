import Foundation
import Observation

/// Push as the screens see it (docs/app-ios.md §5.3): the permission on this device and the one-time offer to turn
/// it on, the route a tapped notification is waiting to take, and a notification that arrived in the foreground.
/// What UIKit reports — the APNs token, the notifications — comes in through `AppDelegate`; what the session and
/// the scene do comes in from `RootView`; the server is told through `PushRegistrar`.
@MainActor
@Observable
final class PushCoordinator {
    /// `UserDefaults`: the offer was made once, on this install. Not a secret.
    nonisolated static let askedKey = "push.permissionAsked"

    /// A notification that came in while the app was in front, numbered so that the same one twice is two.
    struct ForegroundNotice: Equatable, Sendable {
        let serial: Int
        let notice: PushNotice
    }

    /// nil until the permission has been read.
    private(set) var permission: PushPermission?
    /// The explanation sheet is up: "Turn on notifications" or "Not now" (§5.3).
    var isOfferingPermission = false
    /// Where a tapped notification leads, until the tab it is for takes it — after the session is restored and
    /// that tab's first load is in, when the tap started the app.
    private(set) var pendingRoute: PushRoute?
    /// Counts the taps for the Week tab: each one brings it to the front, whether or not its route still waits.
    private(set) var weekTabRequests = 0
    /// Counts the taps for the Home tab (an exam, 1.1), the same way.
    private(set) var homeTabRequests = 0
    private(set) var foregroundNotice: ForegroundNotice?

    @ObservationIgnored private let registrar: PushRegistrar
    @ObservationIgnored private let permissions: any NotificationPermissions
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let remoteRegistration: @MainActor () -> Void
    /// The user the registrar was told about.
    @ObservationIgnored private var activeUserID: Int64?
    @ObservationIgnored private var isAgendaReady = false

    /// - Parameters:
    ///   - remoteRegistration: `UIApplication.registerForRemoteNotifications`, whose answer comes back through
    ///     `tokenReceived`/`tokenFailed`; a stand-in under `-uiTesting`.
    init(
        registrar: PushRegistrar, permissions: any NotificationPermissions, defaults: UserDefaults,
        remoteRegistration: @escaping @MainActor () -> Void
    ) {
        self.registrar = registrar
        self.permissions = permissions
        self.defaults = defaults
        self.remoteRegistration = remoteRegistration
    }

    private var hasAskedPermission: Bool {
        get { defaults.bool(forKey: Self.askedKey) }
        set { defaults.set(newValue, forKey: Self.askedKey) }
    }

    // MARK: - The session and the scene

    /// The session's user changed (docs/app-ios.md §5.1): a login — or another account taking over — registers
    /// this install for the new user; a logout stops. (The device record itself is removed by `SessionStore`
    /// before the logout.)
    func sessionUserChanged(from previous: User?, to current: User?) {
        if let current {
            if current.id != activeUserID {
                start(current)
            }
        } else if previous != nil {
            activeUserID = nil
            Task { await registrar.sessionEnded() }
        }
    }

    /// `scenePhase == .active`: the permission is read again — the user may have changed it in Settings — and,
    /// with a session in use, the token is asked for again and the server is told where this install stands.
    func foregrounded(user: User?) {
        Task { await refreshPermission() }
        guard let user else { return }
        if user.id != activeUserID {
            start(user)
        } else {
            remoteRegistration()
            Task { await registrar.foregrounded() }
        }
    }

    private func start(_ user: User) {
        activeUserID = user.id
        remoteRegistration()
        Task { await registrar.sessionStarted() }
    }

    /// Reads the permission and tells the registrar; the offer is made when it turns out nobody has decided yet.
    func refreshPermission() async {
        let status = await permissions.status()
        permission = status
        await registrar.permissionChanged(status)
        offerPermissionIfNeeded()
    }

    // MARK: - APNs

    func tokenReceived(_ data: Data) {
        Task { await registrar.tokenReceived(data) }
    }

    func tokenFailed(_ error: any Error) {
        Task { await registrar.tokenFailed(error) }
    }

    // MARK: - Notifications

    /// The user tapped a notification (or one started the app): the tab the route is for comes to the front and
    /// takes the route when it can.
    func opened(_ notice: PushNotice) {
        open(notice.route)
    }

    /// A route from outside — a tapped notification, or the widget's link (`AppLink`, docs/app-ios.md §4 "위젯"):
    /// the tab it is for comes to the front and takes it when it can.
    func open(_ route: PushRoute) {
        pendingRoute = route
        switch route.destination {
        case .week: weekTabRequests += 1
        case .home: homeTabRequests += 1
        }
    }

    /// The tab for `destination` takes the route, when the waiting one is for it; a later tap replaces one that
    /// was still waiting.
    func takePendingRoute(for destination: PushRoute.Destination) -> PushRoute? {
        guard let route = pendingRoute, route.destination == destination else { return nil }
        pendingRoute = nil
        return route
    }

    /// A notification came in while the app was in front: the system shows the banner, and the screens refresh.
    func received(_ notice: PushNotice) {
        foregroundNotice = ForegroundNotice(serial: (foregroundNotice?.serial ?? 0) + 1, notice: notice)
    }

    // MARK: - The permission

    /// The first agenda is on screen, or no longer is (another account): the offer is made once, after it.
    func agendaReadyChanged(_ isReady: Bool) {
        isAgendaReady = isReady
        offerPermissionIfNeeded()
    }

    /// Once per install (§5.3): after the first agenda is in, while nobody has decided, and only if the sheet is not
    /// already up.
    private func offerPermissionIfNeeded() {
        guard isAgendaReady, activeUserID != nil, permission == .notDetermined, !hasAskedPermission else { return }
        isOfferingPermission = true
    }

    /// "Turn on notifications": the system asks, the answer goes to the server, and the token is asked for again
    /// now that it may be delivered. From the Settings tab too, while nobody has decided.
    func requestPermission() async {
        hasAskedPermission = true
        isOfferingPermission = false
        let status = await permissions.request()
        permission = status
        await registrar.permissionChanged(status)
        if activeUserID != nil {
            remoteRegistration()
        }
    }

    /// "Not now": the sheet is not shown again; the Settings tab still offers to turn notifications on.
    func declinePermission() {
        hasAskedPermission = true
        isOfferingPermission = false
    }
}
