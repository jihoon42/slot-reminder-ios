import Foundation

/// What the Week tab says between its toolbar and the grid (docs/app-ios.md §4): one status line that is always
/// there, and at most one banner — a paused sync comes before a time zone that differs, so the grid of a small
/// phone keeps its room. Pure: `WeekStatusBar` draws it.
struct WeekStatus: Equatable, Sendable {
    /// The line under the toolbar. It keeps its height whatever it says, so the grid below does not move.
    enum Line: Equatable, Sendable {
        /// Nothing to say: nothing is loaded yet, or the account has no sync to report (demo).
        case blank
        /// A refresh is under way.
        case updating
        /// The 42 data is as of this moment (the agenda's `last_sync_at`).
        case updated(Date)
        /// The last load failed and what is shown comes from the cache; nil when no sync time is known.
        case offline(lastSyncAt: Date?)
    }

    enum Banner: Equatable, Sendable {
        /// The server paused the 42 sync until the user signs in to 42 again.
        case paused
        /// The device is in one zone and the server schedules in another.
        case timeZone(TimeZoneMismatch)
    }

    let line: Line
    let banner: Banner?

    /// - Parameters:
    ///   - mismatch: `AgendaStore.timeZoneMismatch`.
    ///   - isDemo: the demo account is shared and has no sync: it gets no banner.
    ///   - isKept: whether the user answered "Keep" to this pair of zones (`BannerDismissals`).
    static func make(
        syncState: SyncState, isLoading: Bool, mismatch: TimeZoneMismatch?, isDemo: Bool,
        isKept: (TimeZoneMismatch) -> Bool
    ) -> WeekStatus {
        WeekStatus(
            line: line(syncState: syncState, isLoading: isLoading),
            banner: banner(syncState: syncState, mismatch: mismatch, isDemo: isDemo, isKept: isKept))
    }

    static func line(syncState: SyncState, isLoading: Bool) -> Line {
        if isLoading { return .updating }
        switch syncState {
        case .unknown:
            return .blank
        case .synced(let lastSyncAt), .paused(let lastSyncAt):
            return lastSyncAt.map(Line.updated) ?? .blank
        case .offline(let lastSyncAt):
            return .offline(lastSyncAt: lastSyncAt)
        }
    }

    static func banner(
        syncState: SyncState, mismatch: TimeZoneMismatch?, isDemo: Bool, isKept: (TimeZoneMismatch) -> Bool
    ) -> Banner? {
        guard !isDemo else { return nil }
        if case .paused = syncState { return .paused }
        if let mismatch, !isKept(mismatch) { return .timeZone(mismatch) }
        return nil
    }
}

/// The status line's words, and what a failed time zone change says in its banner. Times go through
/// `FormatStyle`, sentences through the String Catalog (docs/app-ios.md §5.4, §8).
enum WeekStatusText {
    /// A sync this recent is "just now": the line is redrawn once a minute, and seconds would stand still on it.
    static let justNowInterval: TimeInterval = 60

    /// nil for a blank line.
    static func text(for line: WeekStatus.Line, now: Date, locale: Locale) -> String? {
        switch line {
        case .blank:
            return nil
        case .updating:
            return String(localized: "Updating…", comment: "Week status line: a refresh is under way")
        case .updated(let lastSyncAt):
            let when = relative(lastSyncAt, now: now, locale: locale)
            return String(
                localized: "Updated \(when)",
                comment:
                    "Week status line: when the 42 data was last synced, as a relative time (2 minutes ago, just now)"
            )
        case .offline(let lastSyncAt?):
            let when = relative(lastSyncAt, now: now, locale: locale)
            return String(
                localized: "Offline · last updated \(when)",
                comment:
                    "Week status line when the server cannot be reached: then when the 42 data was last synced, as a relative time"
            )
        case .offline(nil):
            return String(
                localized: "Offline",
                comment: "Week status line when the server cannot be reached and no sync time is known")
        }
    }

    /// "2 minutes ago", "yesterday"; "just now" within the first minute, and for a time `now` has not reached yet.
    static func relative(_ date: Date, now: Date, locale: Locale) -> String {
        guard now.timeIntervalSince(date) >= justNowInterval else {
            return String(
                localized: "just now",
                comment:
                    "Week status line: stands where a relative time (2 minutes ago) would, for a sync less than a minute old"
            )
        }
        // `Date.RelativeFormatStyle` counts from the moment it runs; the style that takes a reference date is
        // iOS 18. A date as far from that moment as `date` is from `now` gives the words for `now`.
        let style = Date.RelativeFormatStyle(
            presentation: .named, unitsStyle: .wide, locale: locale, capitalizationContext: .middleOfSentence)
        return Date().addingTimeInterval(date.timeIntervalSince(now)).formatted(style)
    }

    /// One line for the time zone banner when `updateMe` failed. A 400 means the server does not know the zone;
    /// anything else is said as it is everywhere.
    static func timeZoneFailure(_ failure: APIFailure) -> String {
        if case .validation = failure {
            return String(
                localized: "The server did not accept this time zone.",
                comment: "Time zone banner: the server answered 400 to the device's time zone")
        }
        return failure.message
    }
}
