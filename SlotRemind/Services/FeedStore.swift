import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// The user's ICS feeds as the feeds screen lists, makes and revokes them (docs/app-ios.md §4, §6). The list is read
/// from the server when the screen is entered and when it is pulled down; nothing is kept on disk. A feed's URL
/// exists only in the answer to `createFeed`, which the screen shows once and this class does not keep.
/// 401s never reach this class: the middleware signs the session out and the call is simply abandoned.
@MainActor
@Observable
final class FeedStore {
    enum LoadState: Equatable, Sendable {
        case idle
        case loading
        case loaded
        /// `listFeeds` failed; `feeds` is what was loaded before, if anything was.
        case failed(APIFailure)
    }

    /// Active feeds, oldest first (the server's order: by creation).
    private(set) var feeds: [Feed] = []
    private(set) var loadState: LoadState = .idle

    @ObservationIgnored private let client: Client
    /// Bumped by `reset()`; a call that outlives it drops its result.
    @ObservationIgnored private var generation = 0

    init(client: Client) {
        self.client = client
    }

    func feed(id: Int64) -> Feed? {
        feeds.first { $0.id == id }
    }

    /// `listFeeds`. A failure keeps what was loaded before.
    func load() async {
        let generation = generation
        loadState = .loading
        let outcome: Result<[Feed], APIFailure>
        do {
            switch try await client.listFeeds(.init()) {
            case .ok(let ok):
                outcome = .success(try ok.body.json.map(Feed.init))
            case .unauthorized:
                outcome = .failure(.unauthorized)  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                outcome = .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            outcome = .failure(APIFailure(thrown: error))
        }
        guard self.generation == generation else { return }
        switch outcome {
        case .success(let feeds):
            self.feeds = Self.ordered(feeds)
            loadState = .loaded
        case .failure(.sessionExpired):
            loadState = .idle
        case .failure(let failure):
            loadState = .failed(failure)
        }
    }

    /// `createFeed`: the feed joins the list, and its URL is returned — the one time it exists. A 503 means this
    /// server has no public address for feed URLs (`.serviceUnavailable`); a 400 that the account has twenty
    /// already.
    func create(_ input: FeedInput) async -> Result<FeedCreated, APIFailure> {
        let generation = generation
        let result: Result<FeedCreated, APIFailure>
        do {
            switch try await client.createFeed(.init(body: .json(.init(input)))) {
            case .created(let created):
                let schema = try created.body.json
                result = FeedCreated(schema).map(Result.success) ?? .failure(.unexpectedResponse(status: 201))
            case .badRequest(let badRequest):
                result = .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                result = .failure(.unauthorized)
            case .undocumented(let status, _):
                result = .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            result = .failure(APIFailure(thrown: error))
        }
        guard self.generation == generation else { return .failure(.sessionExpired) }
        if case .success(let created) = result {
            feeds = Self.ordered(feeds.filter { $0.id != created.feed.id } + [created.feed])
        }
        return result
    }

    /// `revokeFeed`: the URL stops working and the feed leaves the list. nil when it is gone — also when the server
    /// no longer had it, which is what was asked for.
    func revoke(id: Int64) async -> APIFailure? {
        let generation = generation
        let failure: APIFailure?
        do {
            switch try await client.revokeFeed(.init(path: .init(feedId: id))) {
            case .noContent, .notFound:
                failure = nil
            case .unauthorized:
                failure = .unauthorized
            case .undocumented(let status, _):
                failure = APIFailure.unexpected(status: status)
            }
        } catch {
            failure = APIFailure(thrown: error)
        }
        guard self.generation == generation else { return .sessionExpired }
        if failure == nil {
            feeds.removeAll { $0.id == id }
        }
        return failure
    }

    /// The session's user changed (docs/app-ios.md §5.1): a logout or another account forgets the list.
    func sessionUserChanged(from previous: User?, to current: User?) {
        if let previous, previous.id != current?.id {
            reset()
        }
    }

    /// Signed out: forget the list. A call still running drops its result.
    func reset() {
        generation += 1
        feeds = []
        loadState = .idle
    }

    private static func ordered(_ feeds: [Feed]) -> [Feed] {
        feeds.sorted { ($0.createdAt, $0.id) < ($1.createdAt, $1.id) }
    }
}
