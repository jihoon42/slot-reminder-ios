import SwiftUI

/// Evaluations, open slot windows and personal events for the next 14 days (docs/app-ios.md §4), as a system
/// `List` with a section per day (design.md §3). Pull down to ask the server for a 42 sync and reload.
/// The empty state is one reassuring line; nothing explains itself. Debug builds add a one-line readout of the
/// sync state at the bottom until the status line of 3b exists.
struct UpcomingView: View {
    @Environment(SessionStore.self) private var session
    @Environment(AgendaStore.self) private var agenda

    var body: some View {
        NavigationStack {
            TimelineView(.everyMinute) { context in
                let sections = UpcomingSections.make(items: agenda.allItems, now: context.date, timeZone: .current)
                List {
                    ForEach(sections) { section in
                        Section {
                            ForEach(section.items) { item in
                                UpcomingRow(item: item, now: context.date)
                            }
                        } header: {
                            UpcomingDayHeader(day: section.day)
                        }
                    }
                }
                .overlay {
                    if sections.isEmpty {
                        if agenda.isLoading && agenda.weeks.isEmpty {
                            ProgressView()
                        } else {
                            Text(
                                "Nothing scheduled in the next two weeks.",
                                comment: "Upcoming: the empty state, one reassuring line"
                            )
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding()
                        }
                    }
                }
                .refreshable {
                    if let user = session.state.user {
                        await agenda.refresh(user: user, trigger: .pullToRefresh)
                    }
                }
            }
            .navigationTitle(Text("Upcoming", comment: "Tab title: the next 14 days as a list"))
            #if DEBUG
                .safeAreaInset(edge: .bottom) {
                    Text(verbatim: debugReadout)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .padding(8)
                    .background(.bar)
                }
            #endif
        }
    }

    #if DEBUG
        /// Not localized: a developer readout, replaced by the status line and banners of 3b.
        private var debugReadout: String {
            let sync: String
            switch agenda.syncState {
            case .unknown: sync = "unknown"
            case .synced(let date): sync = "synced \(date.map(Self.stamp) ?? "–")"
            case .offline(let date): sync = "offline \(date.map(Self.stamp) ?? "–")"
            case .paused(let date): sync = "paused \(date.map(Self.stamp) ?? "–")"
            }
            let refresh: String
            switch agenda.lastRefresh {
            case nil: refresh = "–"
            case .requested(let requested): refresh = "requested=\(requested)"
            case .notRequested: refresh = "not requested"
            case .failed(let failure): refresh = "failed \(failure)"
            }
            let zone = agenda.timeZoneMismatch.map { "mismatch \($0.server.identifier)" } ?? "ok"
            return "sync: \(sync) · refresh: \(refresh) · tz: \(zone) · loading: \(agenda.isLoading)"
        }

        private static func stamp(_ date: Date) -> String {
            date.formatted(date: .omitted, time: .shortened)
        }
    #endif
}

/// "Today", "Tomorrow", else the weekday and date.
struct UpcomingDayHeader: View {
    let day: Date

    var body: some View {
        if Calendar.current.isDateInToday(day) {
            Text("Today", comment: "Upcoming section header")
        } else if Calendar.current.isDateInTomorrow(day) {
            Text("Tomorrow", comment: "Upcoming section header")
        } else {
            Text(day, format: .dateTime.weekday(.wide).month(.abbreviated).day())
        }
    }
}

/// Kind icon (design.md §4.4), title in `body`, detail in `subheadline` (§4.2), a warning symbol when the server
/// found a class or event overlapping the item. 3b colours the symbol with the conflict token.
struct UpcomingRow: View {
    let item: AgendaItem
    let now: Date

    var body: some View {
        HStack(spacing: 8) {
            Label {
                VStack(alignment: .leading, spacing: 4) {
                    title
                        .font(.body)
                    detail
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: symbol)
            }
            Spacer(minLength: 0)
            if item.hasConflict {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(
                        Text(
                            "Conflict",
                            comment: "Accessibility label of the badge on an item overlapping a class or event")
                    )
            }
        }
    }

    private var symbol: String {
        switch item.kind {
        case .evaluation: "person.2"
        case .slotWindow: "clock"
        case .classOccurrence: "book"
        case .event: "calendar.badge.clock"
        }
    }

    private var title: Text {
        switch item {
        case .evaluation(let evaluation):
            if let project = evaluation.project {
                Text(verbatim: project.name)
            } else {
                Text("Evaluation", comment: "Upcoming row title when the evaluation's project is not known yet")
            }
        case .slotWindow:
            Text("Open slot", comment: "Upcoming row title and grid label for an open, unbooked slot window")
        case .event(let event):
            Text(verbatim: event.title)
        case .classOccurrence(let occurrence):
            Text(verbatim: occurrence.title)
        }
    }

    /// Time range · what kind of thing · how far away. Each piece is a formatted value; only the separators are text.
    private var detail: Text {
        let when: String
        if item.isAllDay {
            when = String(
                localized: "All day", comment: "Upcoming row: shown instead of the time range for an all-day event")
        } else {
            when = (item.startsAt..<item.endsAt).formatted(date: .omitted, time: .shortened)
        }
        let remaining: String
        if item.startsAt <= now {
            remaining = String(localized: "Now", comment: "Upcoming row: the item has started and is not over")
        } else {
            remaining = item.startsAt.formatted(.relative(presentation: .named))
        }
        if let kindDetail {
            return Text(
                "\(when) · \(kindDetail) · \(remaining)",
                comment: "Upcoming row subtitle: time range · detail (role, length or place) · time left"
            )
        }
        return Text("\(when) · \(remaining)", comment: "Upcoming row subtitle without a detail: time range · time left")
    }

    private var kindDetail: String? {
        switch item {
        case .evaluation(let evaluation):
            switch evaluation.role {
            case .corrector:
                String(
                    localized: "Evaluator", comment: "Upcoming row detail: the user evaluates someone (role corrector)")
            case .corrected:
                String(
                    localized: "Being evaluated",
                    comment: "Upcoming row detail: the user is being evaluated (role corrected)"
                )
            }
        case .slotWindow:
            Duration.seconds(item.endsAt.timeIntervalSince(item.startsAt))
                .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
        case .event(let event):
            event.location
        case .classOccurrence(let occurrence):
            occurrence.location
        }
    }
}

#if DEBUG
    #Preview {
        let stores = AppDependencies.makeUITesting()
        UpcomingView()
            .environment(stores.session)
            .environment(stores.agenda)
    }
#endif
