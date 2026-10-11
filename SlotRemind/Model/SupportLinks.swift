import Foundation

/// The two pages the Settings tab links to and App Store Connect points at (docs/app-ios.md §4, §12-3;
/// docs/release.md §0): the privacy policy and the support page, served by the server next to the API. Fixed
/// addresses — should the pages move to another domain, the server redirects and the app does not change.
enum SupportLinks {
    static let host = "api.slotremind.com"

    /// `https://api.slotremind.com/privacy`
    static let privacyPolicy = page("/privacy")
    /// `https://api.slotremind.com/support`
    static let support = page("/support")

    /// `https://<host><path>`.
    static func page(_ path: String) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.path = path
        return components.url ?? URL(filePath: path)
    }
}
