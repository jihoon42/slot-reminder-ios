import Foundation
import Testing

@testable import SlotRemind

/// The Week tab's status line and banner (docs/app-ios.md §4) as tables: what the stores' state makes them, and
/// what the line says. The tests run in English (the scheme's test language).
@MainActor
@Suite("WeekStatus")
struct WeekStatusTests {
    nonisolated static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    nonisolated static let paris = TimeZone(identifier: "Europe/Paris") ?? .gmt
    nonisolated static let newYork = TimeZone(identifier: "America/New_York") ?? .gmt
    nonisolated static let english = Locale(identifier: "en_US")
    /// 2026-10-07T03:00:00Z.
    nonisolated static let now = Date(timeIntervalSince1970: 1_791_342_000)
    nonisolated static let synced = now.addingTimeInterval(-130)
    nonisolated static let inParis = TimeZoneMismatch(device: seoul, server: paris)

    static func status(
        _ syncState: SyncState, isLoading: Bool = false, mismatch: TimeZoneMismatch? = nil, isDemo: Bool = false,
        kept: [TimeZoneMismatch] = []
    ) -> WeekStatus {
        WeekStatus.make(
            syncState: syncState, isLoading: isLoading, mismatch: mismatch, isDemo: isDemo, isKept: kept.contains)
    }

    // MARK: - The line

    @Test(
        "the line says where the sync stands",
        arguments: [
            (SyncState.unknown, false, WeekStatus.Line.blank),
            (.unknown, true, .updating),
            (.synced(lastSyncAt: synced), false, .updated(synced)),
            (.synced(lastSyncAt: synced), true, .updating),
            (.synced(lastSyncAt: nil), false, .blank),  // a demo account: no sync to report
            (.synced(lastSyncAt: nil), true, .updating),
            (.offline(lastSyncAt: synced), false, .offline(lastSyncAt: synced)),
            (.offline(lastSyncAt: nil), false, .offline(lastSyncAt: nil)),
            (.offline(lastSyncAt: synced), true, .updating),
            (.paused(lastSyncAt: synced), false, .updated(synced)),  // the banner says the rest
            (.paused(lastSyncAt: nil), false, .blank),
        ]
    )
    func line(syncState: SyncState, isLoading: Bool, expected: WeekStatus.Line) {
        #expect(Self.status(syncState, isLoading: isLoading).line == expected)
    }

    @Test("the line's words")
    func lineText() {
        func text(_ line: WeekStatus.Line) -> String? {
            WeekStatusText.text(for: line, now: Self.now, locale: Self.english)
        }
        #expect(text(.blank) == nil)
        #expect(text(.updating) == "Updating…")
        #expect(text(.updated(Self.synced)) == "Updated 2 minutes ago")
        #expect(text(.updated(Self.now.addingTimeInterval(-20))) == "Updated just now")
        #expect(text(.offline(lastSyncAt: Self.synced)) == "Offline · last updated 2 minutes ago")
        #expect(text(.offline(lastSyncAt: nil)) == "Offline")
    }

    @Test(
        "a sync is just now for its first minute, then counted from the caller's now",
        arguments: [
            (0.0, "just now"), (-59.0, "just now"), (30.0, "just now"),  // a moment `now` has not reached yet
            (-61.0, "1 minute ago"), (-3_700.0, "1 hour ago"),
            // Days are counted by the calendar, from the moment the test runs: only whole days back are the same
            // day count at any hour (25 hours before 00:30 is two days ago, not yesterday).
            (-86_400.0, "yesterday"), (-172_800.0, "2 days ago"),
        ]
    )
    func relative(offset: Double, expected: String) {
        // A `now` far from the real one: the words must come from the distance between the two dates alone.
        for now in [Self.now, Date().addingTimeInterval(86_400 * 400)] {
            let date = now.addingTimeInterval(offset)
            #expect(WeekStatusText.relative(date, now: now, locale: Self.english) == expected)
        }
    }

    // MARK: - The banner

    @Test("one banner at a time: a paused sync before a time zone that differs")
    func bannerPriority() {
        let synced = SyncState.synced(lastSyncAt: Self.synced)
        let paused = SyncState.paused(lastSyncAt: Self.synced)
        let offline = SyncState.offline(lastSyncAt: Self.synced)
        #expect(Self.status(synced).banner == nil)
        #expect(Self.status(paused).banner == .paused)
        #expect(Self.status(synced, mismatch: Self.inParis).banner == .timeZone(Self.inParis))
        #expect(Self.status(paused, mismatch: Self.inParis).banner == .paused)
        #expect(Self.status(offline, mismatch: Self.inParis).banner == .timeZone(Self.inParis))
        #expect(Self.status(.unknown, isLoading: true, mismatch: Self.inParis).banner == .timeZone(Self.inParis))
    }

    @Test("the demo account gets no banner")
    func demoHasNoBanner() {
        #expect(Self.status(.synced(lastSyncAt: nil), mismatch: Self.inParis, isDemo: true).banner == nil)
        #expect(Self.status(.paused(lastSyncAt: nil), mismatch: Self.inParis, isDemo: true).banner == nil)
        #expect(Self.status(.synced(lastSyncAt: nil), mismatch: Self.inParis, isDemo: true).line == .blank)
    }

    @Test("a pair of zones the user kept is not offered again; another pair is")
    func keptZones() {
        let inNewYork = TimeZoneMismatch(device: Self.seoul, server: Self.newYork)
        let synced = SyncState.synced(lastSyncAt: Self.synced)
        #expect(Self.status(synced, mismatch: Self.inParis, kept: [Self.inParis]).banner == nil)
        #expect(Self.status(synced, mismatch: inNewYork, kept: [Self.inParis]).banner == .timeZone(inNewYork))
        #expect(
            Self.status(.paused(lastSyncAt: Self.synced), mismatch: Self.inParis, kept: [Self.inParis]).banner
                == .paused)
    }

    @Test("Keep hides one device zone beside one server zone, for as long as the object lives")
    func bannerDismissals() {
        let banners = BannerDismissals()
        #expect(!banners.keepsTimeZones(of: Self.inParis))
        banners.keepTimeZones(of: Self.inParis)
        #expect(banners.keepsTimeZones(of: Self.inParis))
        #expect(banners.keepsTimeZones(of: TimeZoneMismatch(device: Self.seoul, server: Self.paris)))
        #expect(!banners.keepsTimeZones(of: TimeZoneMismatch(device: Self.seoul, server: Self.newYork)))
        #expect(!banners.keepsTimeZones(of: TimeZoneMismatch(device: Self.paris, server: Self.seoul)))

        let status = WeekStatus.make(
            syncState: .synced(lastSyncAt: Self.synced), isLoading: false, mismatch: Self.inParis, isDemo: false,
            isKept: { banners.keepsTimeZones(of: $0) })
        #expect(status.banner == nil)
    }

    // MARK: - A failed time zone change

    @Test("a refused time zone is said as that; any other failure as it is everywhere")
    func timeZoneFailure() {
        let refused = "The server did not accept this time zone."
        #expect(WeekStatusText.timeZoneFailure(.validation([:])) == refused)
        #expect(WeekStatusText.timeZoneFailure(.validation(["timezone": "unknown"])) == refused)
        #expect(refused != APIFailure.validation([:]).message)
        #expect(WeekStatusText.timeZoneFailure(.network) == APIFailure.network.message)
        #expect(WeekStatusText.timeZoneFailure(.serverError) == APIFailure.serverError.message)
    }
}
