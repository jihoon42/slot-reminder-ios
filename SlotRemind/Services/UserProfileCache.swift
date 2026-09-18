import Foundation

/// The last profile the server gave us, so a relaunch shows the signed-in app before `getMe` answers
/// (docs/app-ios.md §5.1). Not a secret — login, time zone, locale; the token stays in the Keychain.
struct UserProfileCache {
    static let key = "session.user"

    let defaults: UserDefaults

    func load() -> User? {
        guard let data = defaults.data(forKey: Self.key) else { return nil }
        return try? Self.decoder.decode(User.self, from: data)
    }

    func save(_ user: User?) {
        if let user, let data = try? Self.encoder.encode(user) {
            defaults.set(data, forKey: Self.key)
        } else {
            defaults.removeObject(forKey: Self.key)
        }
    }

    /// Epoch seconds, so a profile survives the round trip unchanged (ISO 8601 would drop fractional seconds).
    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return decoder
    }
}
