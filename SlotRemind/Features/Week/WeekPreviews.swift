#if DEBUG
    import SwiftUI

    /// The Week tab in the states of docs/design.md §6, drawn from the sample week: the design canvas (§8.3).
    /// Every state has a light and a dark preview. "Now" is fixed — Wednesday 2026-10-07, 10:20 — so the canvas
    /// does not change with the time of day.
    private struct WeekStatePreview: View {
        /// Where the sync stands, for the status line and the banner over the grid.
        enum Sync {
            /// Synced two minutes ago: the everyday state.
            case synced
            /// The server cannot be reached; the grid is the cached one.
            case offline
            /// The 42 login expired two days ago.
            case paused
            /// The server schedules in another zone than the device's.
            case timeZone
            /// The same, after "Switch" could not reach the server.
            case timeZoneChangeFailed
        }

        var variant = SampleAgenda.Variant.full
        var isLoaded = true
        var sync = Sync.synced
        /// A long press on this spot: its placeholder is up (design.md §5.10).
        var pressedSlot: GridSlot?

        @Environment(\.locale) private var locale

        var body: some View {
            let zone = TimeZone.current
            let now = SampleAgenda.previewNow(in: zone)
            let weekStart = TimeRules.weekStart(containing: now, in: zone)
            let items = SampleAgenda.items(variant, weekStart: weekStart, timeZone: zone)
            let layout = WeekLayout(items: items, weekStart: weekStart, timeZone: zone)
            NavigationStack {
                WeekContent(
                    layout: layout,
                    now: now,
                    isLoaded: isLoaded,
                    placeholder: WeekPlaceholder.make(isLoaded: isLoaded, isLoading: !isLoaded, layout: layout),
                    status: status(now: now, zone: zone),
                    bannerProgress: sync == .timeZoneChangeFailed
                        ? WeekBannerProgress(message: WeekStatusText.timeZoneFailure(.network)) : WeekBannerProgress(),
                    pressedSlot: pressedSlot
                )
                .navigationTitle(
                    Text(verbatim: WeekText.title(weekStart: weekStart, timeZone: zone, now: now, locale: locale))
                )
                .navigationBarTitleDisplayMode(.inline)
            }
        }

        /// What the stores' state would make of it (`WeekStatus.make`), for a regular account.
        private func status(now: Date, zone: TimeZone) -> WeekStatus {
            let lastSyncAt = now.addingTimeInterval(-130)
            let syncState: SyncState
            switch sync {
            case .synced, .timeZone, .timeZoneChangeFailed: syncState = .synced(lastSyncAt: lastSyncAt)
            case .offline: syncState = .offline(lastSyncAt: lastSyncAt)
            case .paused: syncState = .paused(lastSyncAt: now.addingTimeInterval(-2 * 86_400))
            }
            var mismatch: TimeZoneMismatch?
            if sync == .timeZone || sync == .timeZoneChangeFailed {
                mismatch = TimeZone(identifier: UITestTransport.zone(awayFrom: zone, now: now))
                    .map { TimeZoneMismatch(device: zone, server: $0) }
            }
            return WeekStatus.make(
                syncState: syncState, isLoading: !isLoaded, mismatch: mismatch, isDemo: false, isKept: { _ in false })
        }
    }

    #Preview("Week · everything") {
        WeekStatePreview()
    }

    #Preview("Week · everything · dark") {
        WeekStatePreview().preferredColorScheme(.dark)
    }

    #Preview("Week · nothing this week") {
        WeekStatePreview(variant: .empty)
    }

    #Preview("Week · nothing this week · dark") {
        WeekStatePreview(variant: .empty).preferredColorScheme(.dark)
    }

    #Preview("Week · slot windows only") {
        WeekStatePreview(variant: .slotWindowsOnly)
    }

    #Preview("Week · slot windows only · dark") {
        WeekStatePreview(variant: .slotWindowsOnly).preferredColorScheme(.dark)
    }

    #Preview("Week · evaluations") {
        WeekStatePreview(variant: .evaluations)
    }

    #Preview("Week · evaluations · dark") {
        WeekStatePreview(variant: .evaluations).preferredColorScheme(.dark)
    }

    #Preview("Week · conflicts") {
        WeekStatePreview(variant: .conflicts)
    }

    #Preview("Week · conflicts · dark") {
        WeekStatePreview(variant: .conflicts).preferredColorScheme(.dark)
    }

    #Preview("Week · first load") {
        WeekStatePreview(variant: .empty, isLoaded: false)
    }

    #Preview("Week · first load · dark") {
        WeekStatePreview(variant: .empty, isLoaded: false).preferredColorScheme(.dark)
    }

    #Preview("Week · offline") {
        WeekStatePreview(sync: .offline)
    }

    #Preview("Week · offline · dark") {
        WeekStatePreview(sync: .offline).preferredColorScheme(.dark)
    }

    #Preview("Week · sync paused") {
        WeekStatePreview(sync: .paused)
    }

    #Preview("Week · sync paused · dark") {
        WeekStatePreview(sync: .paused).preferredColorScheme(.dark)
    }

    #Preview("Week · time zone differs") {
        WeekStatePreview(sync: .timeZone)
    }

    #Preview("Week · time zone differs · dark") {
        WeekStatePreview(sync: .timeZone).preferredColorScheme(.dark)
    }

    #Preview("Week · time zone change failed") {
        WeekStatePreview(sync: .timeZoneChangeFailed)
    }

    #Preview("Week · time zone change failed · dark") {
        WeekStatePreview(sync: .timeZoneChangeFailed).preferredColorScheme(.dark)
    }

    #Preview("Week · all-day strip") {
        WeekStatePreview(variant: .allDay)
    }

    #Preview("Week · all-day strip · dark") {
        WeekStatePreview(variant: .allDay).preferredColorScheme(.dark)
    }

    #Preview("Week · longer axis") {
        WeekStatePreview(variant: .extendedAxis)
    }

    #Preview("Week · longer axis · dark") {
        WeekStatePreview(variant: .extendedAxis).preferredColorScheme(.dark)
    }

    #Preview("Week · past midnight") {
        WeekStatePreview(variant: .pastMidnight)
    }

    #Preview("Week · past midnight · dark") {
        WeekStatePreview(variant: .pastMidnight).preferredColorScheme(.dark)
    }

    #Preview("Week · long press") {
        WeekStatePreview(pressedSlot: GridSlot(dayIndex: 6, minute: 11 * 60 + 15))
    }

    #Preview("Week · long press · dark") {
        WeekStatePreview(pressedSlot: GridSlot(dayIndex: 6, minute: 11 * 60 + 15)).preferredColorScheme(.dark)
    }
#endif
