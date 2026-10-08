import Foundation

/// Keeps the session credentials and the install id in the secret store, off the main actor.
///
/// `AuthMiddleware` reads the token here. A 401 lands here first (`markExpired`) and reaches
/// `SessionStore` through `expirations`, which is how "401 is handled in one place" (docs/app-ios.md §5.1)
/// works without the store and the client referencing each other at construction.
actor SessionVault {
    struct Credentials: Codable, Equatable, Sendable {
        let token: String
        let expiresAt: Date
    }

    /// What the secret store held when the vault was created.
    enum Restored: Equatable, Sendable {
        case none
        /// There was a session but `expiresAt` had passed; it has been deleted.
        case expired
        case active(expiresAt: Date)
    }

    static let sessionKey = "session"
    static let installIDKey = "install_id"

    /// Stable per-install id for `registerDevice`; survives reinstalls together with the Keychain (§2).
    nonisolated let installID: String
    nonisolated let restored: Restored
    /// One element per 401 that `AuthMiddleware` reported; `SessionStore` listens.
    nonisolated let expirations: AsyncStream<Void>

    private let secrets: any SecretStore
    private let continuation: AsyncStream<Void>.Continuation
    private var credentials: Credentials?

    init(secrets: any SecretStore, now: Date = Date()) {
        self.secrets = secrets
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        expirations = stream
        self.continuation = continuation

        if let existing = try? secrets.read(Self.installIDKey), !existing.isEmpty {
            installID = existing
        } else {
            let fresh = UUID().uuidString.lowercased()
            try? secrets.write(fresh, key: Self.installIDKey)
            installID = fresh
        }

        let stored = (try? secrets.read(Self.sessionKey))
            .flatMap { try? Self.decoder.decode(Credentials.self, from: Data($0.utf8)) }
        if let stored, stored.expiresAt > now {
            credentials = stored
            restored = .active(expiresAt: stored.expiresAt)
        } else {
            credentials = nil
            if stored != nil {
                try? secrets.delete(Self.sessionKey)
            }
            restored = stored == nil ? .none : .expired
        }
    }

    var token: String? { credentials?.token }
    var expiresAt: Date? { credentials?.expiresAt }

    func store(_ credentials: Credentials) throws {
        try secrets.write(try Self.encoded(credentials), key: Self.sessionKey)
        self.credentials = credentials
    }

    /// A session as it is kept under `sessionKey`. `-uiTesting` writes one into its in-memory store to start
    /// signed in.
    static func encoded(_ credentials: Credentials) throws -> String {
        String(decoding: try encoder.encode(credentials), as: UTF8.self)
    }

    func clear() throws {
        credentials = nil
        try secrets.delete(Self.sessionKey)
    }

    /// `AuthMiddleware`'s 401 handler: forget the token, then wake the store. A 401 on a request that carried
    /// another token — the session it belonged to was replaced by signing in to 42 again, and revoked — says
    /// nothing about the session in use and is ignored.
    func markExpired(token: String) {
        guard credentials?.token == token else { return }
        credentials = nil
        try? secrets.delete(Self.sessionKey)
        continuation.yield()
    }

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
