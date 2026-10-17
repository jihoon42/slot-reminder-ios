import SwiftUI

/// The Home tab (docs/app-ios.md §4 "Home"): this month's logtime against the campus's daily cap and monthly
/// baselines, and the exams the user is registered for with what they overlap, in a system `List` of two sections
/// (design.md §3). A section the server has switched off for the account is not shown; with both off the tab is
/// one reassuring line. Pull down to read both again and ask the server for a 42 sync, which brings the next
/// logtime and exam reads forward. A tapped exam notification is taken here (§5.3): once the session and the
/// first load are in, its route goes through `Router.resolve` and the exam's sheet opens.
struct HomeView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AgendaStore.self) private var agenda
    @Environment(HomeStore.self) private var home
    @Environment(Router.self) private var router
    @Environment(PushCoordinator.self) private var push

    /// The exam that was tapped, or that a notification led to: its sheet is up.
    @State private var selectedExam: Exam?
    /// Why a notification's exam could not be opened; shown in an alert.
    @State private var routeMessage: String?

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                HomeContent(
                    logtime: home.logtime, exams: home.exams, loadState: home.loadState, now: context.date,
                    onRetry: { Task { await home.load() } }, onSelectExam: { selectedExam = $0 }
                )
                .refreshable {
                    await refresh()
                }
                .navigationTitle(
                    Text("Home", comment: "Tab title: this month's logtime and the exams the user is registered for"))
            }
        }
        .sheet(item: $selectedExam) { exam in
            ExamDetailSheet(exam: exam, timeZone: .current)
        }
        .alert(Text(verbatim: routeMessage ?? ""), isPresented: isShowingRouteMessage) {}
        .task {
            if home.loadState == .idle {
                await home.load()
            }
        }
        // A tapped exam notification: taken as soon as there is a session and a first load to look in.
        .onChange(of: push.pendingRoute, initial: true) {
            takePendingRoute()
        }
        .onChange(of: canTakeRoute) {
            takePendingRoute()
        }
    }

    /// Both reads again, and a 42 sync asked for at the same time: the server reads the logtime and the exams
    /// again within a quarter of an hour of a request.
    private func refresh() async {
        let reload = Task { await home.load() }
        if let user = session.state.user {
            await agenda.refresh(user: user, trigger: .pullToRefresh)
        }
        await reload.value
    }

    // MARK: - A tapped notification

    private var canTakeRoute: Bool {
        session.state.user != nil && home.isFirstLoadOver
    }

    private var isShowingRouteMessage: Binding<Bool> {
        Binding {
            routeMessage != nil
        } set: { isPresented in
            if !isPresented {
                routeMessage = nil
            }
        }
    }

    private func takePendingRoute() {
        guard canTakeRoute, push.pendingRoute != nil, let route = push.takePendingRoute(for: .home) else { return }
        Task {
            switch await router.resolve(route, around: Date()) {
            case .exam(let exam):
                selectedExam = exam
            case .notFound:
                routeMessage = NotificationText.lookupMessage(.notFound, route: route)
            case .failed(let failure):
                routeMessage = NotificationText.lookupMessage(failure, route: route)
            case .item, .time, .week, .login, .weekTab:
                break  // the Week tab's routes never come here
            }
        }
    }
}

/// The Home tab under its navigation bar, as values (design.md §6): the two sections, what stands in for them
/// while there is nothing to show, and the line over them when a reload failed.
struct HomeContent: View {
    let logtime: LogtimeMonth?
    let exams: ExamList?
    let loadState: HomeStore.LoadState
    let now: Date
    var onRetry: () -> Void = {}
    var onSelectExam: (Exam) -> Void = { _ in }

    @Environment(\.locale) private var locale

    private var showsLogtime: Bool { logtime?.isEnabled == true }
    private var showsExams: Bool { exams?.isEnabled == true }
    private var hasSections: Bool { showsLogtime || showsExams }

    var body: some View {
        List {
            if case .failed(let failure) = loadState, hasSections {
                Section {
                    Label {
                        Text(verbatim: failure.message)
                    } icon: {
                        Image(systemName: FeedsContent.symbol(for: failure))
                    }
                    Button(action: onRetry) {
                        Text("Try again", comment: "Button: repeat a load that failed")
                    }
                }
            }
            if let logtime, logtime.isEnabled {
                LogtimeSection(month: logtime, summary: LogtimeSummary.make(logtime, now: now), now: now)
            }
            if let exams, exams.isEnabled {
                ExamsSection(
                    exams: ExamSelection.upcoming(exams.items, now: now), asOf: exams.asOf, now: now,
                    onSelect: onSelectExam)
            }
        }
        .overlay {
            if !hasSections {
                placeholder
            }
        }
    }

    @ViewBuilder private var placeholder: some View {
        switch loadState {
        case .idle, .loading:
            ProgressView()
                .accessibilityIdentifier("home.loading")
        case .failed(let failure):
            ContentUnavailableView {
                Label {
                    Text("Could not load your home", comment: "Home: the first load failed")
                } icon: {
                    Image(systemName: FeedsContent.symbol(for: failure))
                }
            } description: {
                Text(verbatim: failure.message)
            } actions: {
                Button(action: onRetry) {
                    Text("Try again", comment: "Button: repeat a load that failed")
                }
            }
        case .loaded:
            ContentUnavailableView {
                Label {
                    Text(
                        "Nothing here yet",
                        comment: "Home, empty state: neither logtime nor exams are on for the account")
                } icon: {
                    Image(systemName: "house")
                }
            } description: {
                Text(
                    "Logtime and exams are not available for this account yet.",
                    comment: "Home, empty state: the server has not switched the two mirrors on for the account")
            }
            .accessibilityIdentifier("home.placeholder")
        }
    }
}

/// This month's logtime (design.md §3): the month and the counted time, the logged time when the cap cut some of
/// it, when the server last read the intra; then a progress row per baseline, the daily totals, and a footer with
/// the cap and the pace — or, with every mark reached, the days left in the month.
struct LogtimeSection: View {
    let month: LogtimeMonth
    let summary: LogtimeSummary
    let now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: HomeText.monthTitle(month.month, timeZone: month.timeZone, locale: locale))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if month.asOf == nil {
                    Text(verbatim: HomeText.notReadYet)
                        .font(.body)
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: HomeText.time(summary.countedSeconds, locale: locale))
                        .font(.title2.weight(.semibold))
                    if summary.uncountedSeconds > 0 {
                        Text(verbatim: HomeText.logged(summary.totalSeconds, locale: locale))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Text(verbatim: HomeText.updated(asOf: month.asOf, now: now, locale: locale))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home.logtime")
            if month.asOf != nil {
                ForEach(summary.baselines, id: \.hours) { baseline in
                    BaselineRow(baseline: baseline)
                }
                NavigationLink {
                    LogtimeDaysView(month: month)
                } label: {
                    Text("Daily totals", comment: "Home row and screen title: the logtime of each day of the month")
                }
                .accessibilityIdentifier("home.logtime.days")
            }
        } header: {
            Text("Logtime", comment: "Home section: the time logged in at the campus this month")
        } footer: {
            if month.asOf != nil {
                VStack(alignment: .leading, spacing: 4) {
                    if let cap = month.dailyCapHours {
                        if summary.uncountedSeconds > 0 {
                            Text(
                                verbatim: HomeText.overCapNote(
                                    uncountedSeconds: summary.uncountedSeconds, days: summary.daysOverCap,
                                    locale: locale))
                        } else {
                            Text(verbatim: HomeText.capNote(capHours: cap, locale: locale))
                        }
                    }
                    if let next = summary.nextBaseline, let perDay = summary.secondsPerDayNeeded {
                        Text(
                            verbatim: HomeText.paceNote(
                                daysLeft: summary.daysLeft, secondsPerDay: perDay, baselineHours: next.hours,
                                locale: locale))
                    } else if summary.isEveryBaselineReached, summary.daysLeft > 0 {
                        Text(verbatim: HomeText.daysLeftNote(daysLeft: summary.daysLeft))
                    }
                }
            }
        }
    }
}

/// A baseline as a system progress bar: the mark on the left, what is left to it — or that it is reached — on
/// the right.
struct BaselineRow: View {
    let baseline: LogtimeSummary.Baseline

    @Environment(\.locale) private var locale

    var body: some View {
        ProgressView(value: baseline.fraction) {
            HStack(alignment: .firstTextBaseline) {
                Text(verbatim: HomeText.hours(baseline.hours, locale: locale))
                Spacer(minLength: 8)
                if baseline.isReached {
                    Label {
                        Text(verbatim: HomeText.reached)
                    } icon: {
                        Image(systemName: "checkmark")
                            .foregroundStyle(Token.accent)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: HomeText.remaining(baseline.remainingSeconds, locale: locale))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        // The separator under the row runs from the row's leading edge, not from the right-hand text's.
        .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.baseline.\(baseline.hours)")
    }
}

/// The exams the user is registered for that are not over: a row each, with the badges of what they overlap; one
/// line when there are none, or when the server has not read the intra yet.
struct ExamsSection: View {
    let exams: [Exam]
    let asOf: Date?
    let now: Date
    var onSelect: (Exam) -> Void = { _ in }

    @Environment(\.locale) private var locale

    var body: some View {
        Section {
            if asOf == nil {
                Text(verbatim: HomeText.notReadYet)
                    .foregroundStyle(.secondary)
            } else if exams.isEmpty {
                Text("No exams registered.", comment: "Home, exams: the reassuring line when there is none ahead")
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("home.exams.empty")
            } else {
                ForEach(exams) { exam in
                    Button {
                        onSelect(exam)
                    } label: {
                        ExamRow(exam: exam, now: now)
                    }
                    // A row that opens a sheet reads as content, not as a link in the accent colour.
                    .tint(.primary)
                    .accessibilityIdentifier("home.exam.\(exam.id)")
                }
            }
        } header: {
            Text("Exams", comment: "Home section: the exams the user is registered for on the intra")
        } footer: {
            if asOf != nil {
                Text(verbatim: HomeText.updated(asOf: asOf, now: now, locale: locale))
            }
        }
    }
}

/// Kind symbol (design.md §4.4), name in `body`, when and where in `subheadline` (§4.2), and on the right the
/// conflict badge of the grid and the Upcoming list and the badge for a slot left open during the exam.
struct ExamRow: View {
    let exam: Exam
    let now: Date

    @Environment(\.locale) private var locale

    var body: some View {
        HStack(spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: exam.name)
                        .font(.body)
                    Text(verbatim: HomeText.examSubtitle(exam, now: now, timeZone: .current, locale: locale))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: Exam.symbolName)
                    .foregroundStyle(Token.accent)
            }
            Spacer(minLength: 0)
            if exam.hasOpenSlots {
                Image(systemName: Exam.openSlotSymbolName)
                    .foregroundStyle(Token.conflictBadge)
                    .accessibilityLabel(
                        Text(
                            "Open slot during the exam",
                            comment: "Accessibility label of the badge on an exam the user has a slot open during"))
            }
            if exam.hasConflict {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(Token.conflictBadge)
                    .accessibilityLabel(
                        Text(
                            "Conflict",
                            comment: "Accessibility label of the badge on an item overlapping a class or event"))
            }
        }
        // The whole row, its blank end included, is the tap target.
        .contentShape(Rectangle())
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting()
        HomeView()
            .environment(stores: stores)
    }
#endif
