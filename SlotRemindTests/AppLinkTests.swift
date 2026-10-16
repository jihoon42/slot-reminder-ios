import Foundation
import Testing

@testable import SlotRemind

/// The links the app answers from outside the login (docs/app-ios.md §4 "위젯"): the widget's `slotreminder://week`
/// with or without a day, and nothing else.
@Suite("AppLink")
struct AppLinkTests {
    static let seoul = TimeZone(identifier: "Asia/Seoul") ?? .gmt
    static let thursday = LocalDate(year: 2026, month: 10, day: 8)

    /// (the link, the route — nil for a link that is not the app's to open this way).
    static let week: PushRoute? = PushRoute.week
    static let thursdayRoute: PushRoute? = PushRoute.day(thursday)
    static let nobody: PushRoute? = nil

    static let table: [(String, PushRoute?)] = [
        ("slotreminder://week", week),
        ("SLOTREMINDER://Week", week),
        ("slotreminder://week?day=2026-10-08", thursdayRoute),
        ("slotreminder://week?other=1&day=2026-10-08", thursdayRoute),
        ("slotreminder://week?day=2026-10-8", week),
        ("slotreminder://week?day=", week),
        ("slotreminder://week?day=tomorrow", week),
        ("slotreminder://auth?code=abc", nobody),
        ("slotreminder://auth?error=access_denied", nobody),
        ("slotreminder://evaluation?id=1", nobody),
        ("slotreminder://", nobody),
        ("https://api.slotremind.com/week", nobody),
        ("telecadeta://week", nobody),
    ]

    @Test("a link and where it leads", arguments: table)
    func route(link: String, expected: PushRoute?) throws {
        let url = try #require(URL(string: link))
        #expect(AppLink.route(for: url) == expected, "\(link)")
    }

    @Test("the widget's link parses back to the day it names, and the login's callback is left to the login")
    func roundTrip() {
        let thursday = TimeRules.calendar(in: Self.seoul).date(
            from: DateComponents(year: 2026, month: 10, day: 8, hour: 14))
        let url = WidgetLink.url(day: thursday, timeZone: Self.seoul)
        #expect(url.absoluteString == "slotreminder://week?day=2026-10-08")
        #expect(AppLink.route(for: url) == PushRoute.day(Self.thursday))
        #expect(AppLink.route(for: WidgetLink.url(day: nil, timeZone: Self.seoul)) == PushRoute.week)
        if let callback = URL(string: "slotreminder://auth?code=one-time") {
            #expect(AppLink.route(for: callback) == nil)
            #expect(LoginLink.parse(callback) == .success("one-time"))
        }
    }
}
