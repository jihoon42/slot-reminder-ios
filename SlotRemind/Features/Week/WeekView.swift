import AuthenticationServices
import SwiftUI

/// The Week tab (docs/app-ios.md §4): the grid of `WeekGrid` for one week, moved between weeks by the toolbar
/// arrows, a sideways swipe or "Today". The four weeks around today are kept loaded by `RootView`'s refresh; a week
/// further away is read when the user gets to it, without asking for a 42 sync. The title is the week's range.
/// Over the grid sit the status line and, when the sync is paused or the time zones differ, a banner whose buttons
/// act through the stores: signing in to 42 again, or moving the server to the device's zone. A tapped notification
/// is taken here (docs/app-ios.md §5.3): once the session and the first agenda are in, its route goes through
/// `Router.resolve` — the week moves, a detail sheet opens, the grid scrolls to a time, or the 42 login is done
/// again.
struct WeekView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AgendaStore.self) private var agenda
    @Environment(TimetableStore.self) private var timetables
    @Environment(Router.self) private var router
    @Environment(PushCoordinator.self) private var push
    @Environment(BannerDismissals.self) private var banners
    @Environment(\.locale) private var locale
    @Environment(\.webAuthenticationSession) private var browser

    @State private var selection = WeekSelection()
    @State private var entersFrom: Edge = .trailing
    @State private var scrollTrigger = 0
    /// The time the grid scrolls to on the next trigger; nil for the first position.
    @State private var scrollMinute: Int?
    /// Why a notification's evaluation could not be opened; shown in an alert.
    @State private var routeFailure: APIFailure?
    /// The block or all-day chip that was tapped: its detail sheet is up.
    @State private var selectedItem: AgendaItem?
    @State private var bannerProgress = WeekBannerProgress()
    /// The spot a long press is on, and — once the timetables are known — what its dialog offers.
    @State private var pressedSlot: GridSlot?
    @State private var pressMenu: LongPressMenu?
    /// The editor the dialog opened.
    @State private var editing: WeekEditing?
    /// The editor to open once the one up has closed: the class editor after a timetable was made for it.
    @State private var editingNext: WeekEditing?

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let zone = agenda.timeZone
                let current = TimeRules.weekStart(containing: context.date, in: zone)
                let weekStart = selection.weekStart(current: current)
                let week = agenda.weeks[weekStart]
                let layout = WeekLayout(
                    items: week?.items ?? [], weekStart: weekStart, timeZone: zone, now: context.date)
                let title = WeekText.title(weekStart: weekStart, timeZone: zone, now: context.date, locale: locale)
                let status = WeekStatus.make(
                    syncState: agenda.syncState, isLoading: agenda.isLoading, mismatch: agenda.timeZoneMismatch,
                    isDemo: session.state.user?.isDemo ?? true, isKept: { banners.keepsTimeZones(of: $0) })
                WeekContent(
                    layout: layout,
                    now: context.date,
                    isLoaded: week != nil,
                    placeholder: .make(isLoaded: week != nil, isLoading: agenda.isLoading, layout: layout),
                    status: status,
                    bannerProgress: bannerProgress,
                    scrollTrigger: scrollTrigger,
                    scrollMinute: scrollMinute,
                    entersFrom: entersFrom,
                    onSelect: { selectedItem = $0 },
                    onRefresh: { await refresh(showing: weekStart) },
                    onSignIn: signInAgain,
                    onSwitchTimeZone: switchTimeZone,
                    onKeepTimeZone: { banners.keepTimeZones(of: $0) },
                    pressedSlot: pressedSlot,
                    pressMenu: pressMenu,
                    onLongPress: { press($0, in: layout) },
                    onMenuChoice: choose
                )
                // What went wrong belongs to the banner it happened on.
                .onChange(of: status.banner) {
                    bannerProgress = WeekBannerProgress()
                }
                .simultaneousGesture(
                    DragGesture(minimumDistance: 20).onEnded { value in
                        if let weeks = WeekSwipe.weekDelta(for: value.translation) {
                            move(by: weeks, current: current)
                        }
                    }
                )
                .navigationTitle(Text(verbatim: title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    toolbar(title: title, current: current)
                }
                .task(id: weekStart) {
                    await loadIfNeeded(weekStart)
                }
            }
        }
        // The weeks are keyed in the display zone: a Monday of the old zone is not one of the new.
        .onChange(of: agenda.timeZone) {
            selection.showCurrentWeek()
        }
        .sheet(item: $selectedItem) { item in
            ItemDetailSheet(item: item, timeZone: agenda.timeZone)
        }
        .sheet(item: $editing, onDismiss: continueEditing) { editing in
            switch editing {
            case .newEvent(let start):
                EventEditor(event: nil, suggestedStart: start, allDayZone: allDayZone, timeZone: agenda.timeZone)
            case .newClass(let timetable, let cell):
                TimetableItemEditor(timetable: timetable, item: nil, firstCell: cell)
            case .newTimetable(let cell):
                TimetableSetEditor(timetable: nil) { created in
                    editingNext = .newClass(created, cell)
                }
            }
        }
        // The dialog on a pressed spot names the timetables of that day: read them once, before the first press.
        .task {
            if timetables.loadState == .idle {
                await timetables.load()
            }
        }
        // A tapped notification: taken as soon as there is a session and a first agenda to look in.
        .onChange(of: push.pendingRoute, initial: true) {
            takePendingRoute()
        }
        .onChange(of: canTakeRoute) {
            takePendingRoute()
        }
        .alert(
            Text(verbatim: routeFailure.map { NotificationText.lookupMessage($0) } ?? ""),
            isPresented: isShowingRouteFailure
        ) {}
    }

    // MARK: - A tapped notification

    /// The session is in and the first agenda load is over — something on hand, or the attempt ended.
    private var canTakeRoute: Bool {
        session.state.user != nil && agenda.isFirstLoadOver
    }

    private var isShowingRouteFailure: Binding<Bool> {
        Binding {
            routeFailure != nil
        } set: { isPresented in
            if !isPresented {
                routeFailure = nil
            }
        }
    }

    private func takePendingRoute() {
        guard canTakeRoute, push.pendingRoute != nil, let route = push.takePendingRoute(for: .week) else { return }
        Task {
            let zone = agenda.timeZone
            let now = Date()
            switch await router.resolve(route, around: now) {
            case .item(let item):
                show(weekContaining: item.startsAt, zone: zone, now: now)
                selectedItem = item
            case .time(let date):
                show(weekContaining: date, zone: zone, now: now)
                scrollMinute = TimeRules.wallClockMinutes(date, in: zone)
                scrollTrigger += 1
            case .week(let date):
                show(weekContaining: date, zone: zone, now: now)
                scrollMinute = nil
                scrollTrigger += 1
            case .login:
                signInAgain()
            case .notFound:
                routeFailure = .notFound
            case .failed(let failure):
                routeFailure = failure
            case .weekTab, .exam:
                break  // an exam's route is the Home tab's and never taken here
            }
        }
    }

    /// The week with `date` in it comes in from the side it lies on; nothing moves when it is the week on screen.
    private func show(weekContaining date: Date, zone: TimeZone, now: Date) {
        let current = TimeRules.weekStart(containing: now, in: zone)
        let shown = selection.weekStart(current: current)
        let target = TimeRules.weekStart(containing: date, in: zone)
        guard target != shown else { return }
        slide(from: target > shown ? .trailing : .leading) {
            selection.show(weekContaining: date, current: current, timeZone: zone)
        }
    }

    /// The zone the server keeps for the user, where an all-day event's midnights are (docs/app-ios.md §5.4).
    private var allDayZone: TimeZone {
        session.state.user?.timeZone ?? .current
    }

    @ToolbarContentBuilder
    private func toolbar(title: String, current: Date) -> some ToolbarContent {
        // The navigation title, drawn here so that it may shrink: "28 sept. – 4 oct." beside "Aujourd'hui" is
        // wider than a 375 pt bar leaves, and a title cut to "28 sept. –…" does not say which week this is.
        ToolbarItem(placement: .principal) {
            Text(verbatim: title)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
        }
        ToolbarItemGroup(placement: .topBarLeading) {
            Button {
                move(by: -1, current: current)
            } label: {
                Label {
                    Text("Previous week", comment: "Week toolbar: show the week before")
                } icon: {
                    Image(systemName: "chevron.left")
                }
            }
            Button {
                move(by: 1, current: current)
            } label: {
                Label {
                    Text("Next week", comment: "Week toolbar: show the week after")
                } icon: {
                    Image(systemName: "chevron.right")
                }
            }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            NavigationLink {
                NotificationHistoryView()
            } label: {
                Label {
                    Text("Notifications", comment: "Week toolbar and screen title: the notification history")
                } icon: {
                    Image(systemName: "bell")
                }
            }
            .accessibilityIdentifier("week.notifications")
            Button {
                showToday(current: current)
            } label: {
                Text(
                    "Today",
                    comment: "Upcoming section header; Week toolbar: back to this week, then to the current time")
            }
        }
    }

    private func move(by weeks: Int, current: Date) {
        slide(from: weeks > 0 ? .trailing : .leading) {
            selection.move(by: weeks, current: current, timeZone: agenda.timeZone)
        }
    }

    /// From another week: back to this one. On this week: scroll to an hour before now (docs/app-ios.md §4).
    private func showToday(current: Date) {
        switch selection.todayAction(current: current) {
        case .showCurrentWeek:
            slide(from: selection.weekStart(current: current) < current ? .trailing : .leading) {
                selection.showCurrentWeek()
            }
        case .scrollToNow:
            scrollMinute = nil
            scrollTrigger += 1
        }
    }

    /// Changes the week with the new one coming in from `edge`. The edge is set a turn earlier than the change:
    /// the week on screen has to be redrawn knowing which way to leave before it is removed.
    private func slide(from edge: Edge, _ change: @escaping @MainActor () -> Void) {
        entersFrom = edge
        Task { @MainActor in
            withAnimation {
                change()
            }
        }
    }

    /// "Sign in" on the paused banner: the 42 round trip again (docs/app-ios.md §5.1). The same account back means a
    /// new token and nothing else, so the status and the agenda are read again here; another account is a new
    /// session user, which `RootView` hands to the agenda store. A closed browser leaves everything as it was.
    private func signInAgain() {
        Task {
            bannerProgress = WeekBannerProgress(isBusy: true)
            let outcome = await session.logInAgainWith42 { url in
                try await browser.authenticate(using: url, callbackURLScheme: LoginLink.scheme)
            }
            bannerProgress = WeekBannerProgress()
            switch outcome {
            case .renewed(let user):
                await agenda.refresh(user: user, trigger: .relogin)
            case .switchedAccount, .cancelled:
                break
            case .failed(let error):
                bannerProgress.message = error.message
            }
        }
    }

    /// "Switch" in the time zone dialog: `updateMe` with the device's zone, then every loaded week again from the
    /// server (`TimeZoneSwitch`). When `updateMe` fails nothing is touched and the banner says why.
    private func switchTimeZone(_ mismatch: TimeZoneMismatch) {
        Task {
            bannerProgress = WeekBannerProgress(isBusy: true)
            let failure = await TimeZoneSwitch.perform(to: mismatch.device.identifier, session: session, agenda: agenda)
            bannerProgress = WeekBannerProgress(message: failure.map(WeekStatusText.timeZoneFailure))
        }
    }

    // MARK: - A long press

    /// A long press landed on an empty spot (docs/app-ios.md §4): the placeholder goes up at once, and the dialog
    /// as soon as the timetables are known — they are read now when they are not yet, or could not be.
    private func press(_ slot: GridSlot, in layout: WeekLayout) {
        pressedSlot = slot
        pressMenu = nil
        Task {
            if timetables.loadState != .loaded {
                await timetables.load()
            }
            guard pressedSlot == slot else { return }
            let start = slot.start(in: layout)
            let day = LocalDate(start, in: layout.timeZone)
            pressMenu = LongPressMenu(
                slot: slot, start: start,
                timetables: LongPressMenu.timetables(applyingOn: day, in: timetables.sets))
        }
    }

    /// What the dialog came to: an editor opens, or nothing; the placeholder goes either way.
    private func choose(_ choice: LongPressChoice) {
        defer {
            pressMenu = nil
            pressedSlot = nil
        }
        guard let menu = pressMenu else { return }
        switch choice {
        case .addEvent:
            editing = .newEvent(start: menu.start)
        case .addClass(let timetable):
            editing = .newClass(timetable, menu.slot.classCell)
        case .createTimetable:
            editing = .newTimetable(menu.slot.classCell)
        case .dismissed:
            break
        }
    }

    /// The timetable sheet made a set for a class: now the class editor, once the sheet is down.
    private func continueEditing() {
        if let next = editingNext {
            editingNext = nil
            editing = next
        }
    }

    /// Weeks outside the four a refresh keeps loaded are read when the user gets to them: the agenda only, the 42
    /// sync is left alone (docs/app-ios.md §4).
    private func loadIfNeeded(_ weekStart: Date) async {
        guard let user = session.state.user else { return }
        let warm = AgendaStore.defaultWeekStarts(now: Date(), timeZone: agenda.timeZone)
        guard !warm.contains(weekStart) else { return }
        await agenda.load(weekStarts: [weekStart], user: user, trigger: .navigation)
    }

    /// Pull to refresh: the standard four weeks and, when it is not one of them, the week on screen.
    private func refresh(showing weekStart: Date) async {
        guard let user = session.state.user else { return }
        let zone = TimeZone.current
        var weekStarts = AgendaStore.defaultWeekStarts(now: Date(), timeZone: zone)
        if zone == agenda.timeZone, !weekStarts.contains(weekStart) {
            weekStarts.append(weekStart)
        }
        await agenda.load(weekStarts: weekStarts, user: user, trigger: .pullToRefresh)
    }
}

/// The editor the long-press dialog opened (docs/app-ios.md §4).
enum WeekEditing: Identifiable, Equatable {
    /// A new event from the pressed spot, for an hour.
    case newEvent(start: Date)
    /// A new class in a timetable, its first cell on the pressed spot.
    case newClass(Timetable, CellTime)
    /// No timetable applies on that day: one is made first, then the class.
    case newTimetable(CellTime)

    var id: String {
        switch self {
        case .newEvent(let start): "event:\(start.timeIntervalSince1970)"
        case .newClass(let timetable, _): "class:\(timetable.id)"
        case .newTimetable: "timetable"
        }
    }
}

/// What sits over a grid that has no blocks.
enum WeekPlaceholder: Equatable, Sendable {
    /// The week is being read for the first time.
    case loading
    /// The week is loaded and has nothing in it: the reassuring state (design.md §1.4).
    case empty

    /// nil when the grid has something to show, and when a week could not be loaded at all — there is nothing true
    /// to say over it, and the status line reports the failure.
    static func make(isLoaded: Bool, isLoading: Bool, layout: WeekLayout) -> WeekPlaceholder? {
        guard isLoaded else { return isLoading ? .loading : nil }
        return layout.days.allSatisfy { $0.blocks.isEmpty && $0.allDay.isEmpty } ? .empty : nil
    }
}

/// The Week tab under its navigation bar, as values (design.md §6): `WeekView` fills it from the stores, previews
/// pass each state directly. The status line and the banner sit over the grid and take their height from it.
struct WeekContent: View {
    let layout: WeekLayout
    let now: Date
    /// Whether the week has been read, from the cache or the server.
    var isLoaded = true
    var placeholder: WeekPlaceholder?
    var status = WeekStatus(line: .blank, banner: nil)
    var bannerProgress = WeekBannerProgress()
    var scrollTrigger = 0
    var scrollMinute: Int?
    var entersFrom: Edge = .trailing
    var onSelect: (AgendaItem) -> Void = { _ in }
    var onRefresh: (@Sendable () async -> Void)?
    var onSignIn: () -> Void = {}
    var onSwitchTimeZone: (TimeZoneMismatch) -> Void = { _ in }
    var onKeepTimeZone: (TimeZoneMismatch) -> Void = { _ in }
    var pressedSlot: GridSlot?
    var pressMenu: LongPressMenu?
    var onLongPress: (GridSlot) -> Void = { _ in }
    var onMenuChoice: (LongPressChoice) -> Void = { _ in }

    var body: some View {
        VStack(spacing: 0) {
            WeekStatusBar(
                status: status, now: now, progress: bannerProgress, onSignIn: onSignIn,
                onSwitchTimeZone: onSwitchTimeZone, onKeepTimeZone: onKeepTimeZone)
            WeekGrid(
                layout: layout,
                now: now,
                isLoaded: isLoaded,
                scrollTrigger: scrollTrigger,
                scrollMinute: scrollMinute,
                entersFrom: entersFrom,
                onSelect: onSelect,
                onRefresh: onRefresh,
                pressedSlot: pressedSlot,
                pressMenu: pressMenu,
                onLongPress: onLongPress,
                onMenuChoice: onMenuChoice
            )
            .overlay {
                switch placeholder {
                case .loading:
                    ProgressView()
                case .empty:
                    Text("Nothing scheduled this week.", comment: "Week grid: the empty state, one reassuring line")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                        .allowsHitTesting(false)
                case nil:
                    EmptyView()
                }
            }
        }
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting(options: UITestOptions(startsSignedIn: true))
        WeekView()
            .environment(stores: stores)
            .task {
                if let user = stores.session.state.user {
                    await stores.agenda.refresh(user: user, trigger: .launch)
                }
            }
    }
#endif
