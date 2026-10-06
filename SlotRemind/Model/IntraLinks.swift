import Foundation

/// The pages of the 42 intra the detail sheet opens (docs/app-ios.md §4). The app never writes to 42; these take
/// the user to where they can.
enum IntraLinks {
    /// `https://profile.intra.42.fr/slots`: where the user opens and closes slots.
    static var slots: URL? {
        url(host: "profile.intra.42.fr", percentEncodedPath: "/slots")
    }

    /// `https://projects.intra.42.fr/projects/<slug>`: the project of an evaluation. Whatever the slug contains it
    /// stays one path segment under `/projects/`; nil when there is nothing to point at.
    static func project(slug: String) -> URL? {
        var allowed = CharacterSet.urlPathAllowed
        allowed.remove("/")
        guard
            !slug.isEmpty, slug != ".", slug != "..",
            let segment = slug.addingPercentEncoding(withAllowedCharacters: allowed)
        else {
            return nil
        }
        return url(host: "projects.intra.42.fr", percentEncodedPath: "/projects/\(segment)")
    }

    private static func url(host: String, percentEncodedPath: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = host
        components.percentEncodedPath = percentEncodedPath
        return components.url
    }
}
