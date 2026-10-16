import Foundation
import HTTPTypes
import OpenAPIRuntime

/// Lets a notification of a kind this app does not know through the generated decoder (docs/app-ios.md §4,
/// "알림 이력"). The spec types `Notification.kind` as a closed enum, so the generated client fails the whole page of
/// `listNotifications` on one row with a newer kind — a server ahead of the app would break the history screen.
/// This middleware reads the answer first: every item whose `kind` is not one the generated enum knows gets its
/// `kind` replaced by `standIn` and the original word kept under `data[markKey]`, so the page decodes and the
/// app's model can show the row as what it is (its title and body are rendered by the server anyway) and never
/// mistake it for a digest. An answer that is not JSON of the expected shape is passed on untouched.
///
/// Goes away once the spec makes `kind` an open enum (`anyOf` of the enum and a string).
public struct UnknownKindMiddleware: ClientMiddleware {
    /// The operation whose answer is read.
    public static let operationID = "listNotifications"
    /// Where the original kind is kept: a key the server never writes into `data`.
    public static let markKey = "app_unknown_kind"
    /// The known kind an unknown one is replaced by: the one kind that leads nowhere on its own.
    public static let standIn = "daily_digest"
    /// The most of a body that is read; a larger one is passed on as it is.
    public static let maximumBodySize = 4 << 20

    /// The kinds the generated enum decodes.
    public static let knownKinds: Set<String> = Set(
        Components.Schemas.Notification.kindPayload.allCases.map(\.rawValue))

    public init() {}

    public func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, responseBody) = try await next(request, body, baseURL)
        guard operationID == Self.operationID, response.status == .ok, let responseBody else {
            return (response, responseBody)
        }
        let data: Data
        do {
            data = try await Data(collecting: responseBody, upTo: Self.maximumBodySize)
        } catch {
            // Too large to read here: the decoder gets what the server sent.
            return (response, HTTPBody(try await Data(collecting: responseBody, upTo: .max)))
        }
        return (response, HTTPBody(Self.rewritten(data) ?? data))
    }

    /// `data` with every unknown kind marked and replaced; nil when nothing had to change, or the bytes are not a
    /// page of notifications.
    public static func rewritten(_ data: Data) -> Data? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data), var page = object as? [String: Any],
            var items = page["items"] as? [[String: Any]]
        else {
            return nil
        }
        var changed = false
        for index in items.indices {
            guard let kind = items[index]["kind"] as? String, !knownKinds.contains(kind) else { continue }
            var payload = items[index]["data"] as? [String: Any] ?? [:]
            payload[markKey] = kind
            items[index]["data"] = payload
            items[index]["kind"] = standIn
            changed = true
        }
        guard changed else { return nil }
        page["items"] = items
        return try? JSONSerialization.data(withJSONObject: page)
    }
}
