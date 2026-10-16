import Foundation

/// A link that opens the app from outside the login round trip (docs/app-ios.md §4 "위젯"): the widget's
/// `slotreminder://week`, with `?day=YYYY-MM-DD` when it shows something on a day — the Week tab, at that day's
/// week, through the same `Router` a tapped notification takes. nil for any other link: the 42 login's
/// `slotreminder://auth` callback is `LoginLink`'s, and anything unknown is nobody's.
enum AppLink {
    static func route(for url: URL) -> PushRoute? {
        guard
            let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
            components.scheme?.lowercased() == WidgetLink.scheme,
            components.host?.lowercased() == WidgetLink.host
        else {
            return nil
        }
        let day = components.queryItems?
            .first { $0.name == WidgetLink.dayQuery }?.value
            .flatMap(LocalDate.init(apiString:))
        return day.map(PushRoute.day) ?? .week
    }
}
