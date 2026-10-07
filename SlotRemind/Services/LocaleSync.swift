import Foundation

/// Which of the server's languages this device speaks (docs/app-ios.md §8): the server renders notifications, the
/// daily summary and the ICS titles in `user.locale`, and the app keeps that in step with the device's first
/// preferred language at login and on every return to the foreground (`SessionStore.syncLocale`). The Settings tab
/// only shows the result; there is no language picker in the app.
enum LocaleSync {
    /// The server locale for the device's language list: its first entry decides — `ko-KR` is `ko`, `fr-CA` is
    /// `fr` — and a language the server does not have (`de`, `ja`) is nil: the server's value is left alone then.
    static func serverLocale(forPreferredLanguages languages: [String]) -> ServerLocale? {
        languages.first.flatMap(serverLocale(forLanguage:))
    }

    /// `ko`, `ko-KR`, `ko_KR`, `zh-Hans-CN`: the language is what comes before the first separator, as the server's
    /// own `i18n.Match` reads it.
    static func serverLocale(forLanguage tag: String) -> ServerLocale? {
        let language = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            .split { $0 == "-" || $0 == "_" }
            .first
            .map(String.init)
        return language.flatMap(ServerLocale.init(rawValue:))
    }

    /// Whether `updateMe` is called: the device's language is one the server has, and not the one it uses.
    static func wanted(for user: User, preferredLanguages: [String]) -> ServerLocale? {
        guard let wanted = serverLocale(forPreferredLanguages: preferredLanguages), wanted != user.locale else {
            return nil
        }
        return wanted
    }
}
