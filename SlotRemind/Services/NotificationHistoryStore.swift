import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// The notification history as its screen shows it (docs/app-ios.md §4, §6): pages of `listNotifications`, newest
/// first, read when the screen is entered, pulled down, or scrolled to its end. Nothing is kept on disk. 401s never
/// reach this class: the middleware signs the session out and the call is simply abandoned.
@MainActor
@Observable
final class NotificationHistoryStore {
    enum LoadState: Equatable, Sendable {
        case idle
        case loading
        case loaded
        /// The first page could not be read; `items` is what was loaded before, if anything was.
        case failed(APIFailure)
    }

    /// The spec's default page.
    nonisolated static let pageSize = 30

    /// Every item read so far, newest first, each once.
    private(set) var items: [NotificationItem] = []
    private(set) var loadState: LoadState = .idle
    /// The `offset` of the next page; nil when the list is complete (or nothing has been read).
    private(set) var nextOffset: Int?
    private(set) var isLoadingMore = false
    /// Why the next page could not be read; cleared by the next attempt.
    private(set) var loadMoreFailure: APIFailure?

    @ObservationIgnored private let client: Client
    /// Bumped by `reset()` and by every first page: a page that outlives it is dropped.
    @ObservationIgnored private var generation = 0

    init(client: Client) {
        self.client = client
    }

    /// Whether the screen's end should ask for more.
    var hasMore: Bool { nextOffset != nil }

    /// The first page, replacing what is shown once it has arrived. A failure keeps what was loaded before.
    func load() async {
        generation += 1
        let generation = generation
        loadState = .loading
        loadMoreFailure = nil
        isLoadingMore = false
        let outcome = await fetch(offset: 0)
        guard self.generation == generation else { return }
        switch outcome {
        case .success(let page):
            items = Self.unique(page.items)
            nextOffset = page.nextOffset
            loadState = .loaded
        case .failure(.sessionExpired):
            loadState = .idle
        case .failure(let failure):
            loadState = .failed(failure)
        }
    }

    /// The next page, appended; nothing when there is none or one is on its way.
    func loadMore() async {
        guard let offset = nextOffset, !isLoadingMore, loadState == .loaded else { return }
        let generation = generation
        isLoadingMore = true
        loadMoreFailure = nil
        let outcome = await fetch(offset: offset)
        guard self.generation == generation else { return }
        isLoadingMore = false
        switch outcome {
        case .success(let page):
            items = Self.unique(items + page.items)
            nextOffset = page.nextOffset
        case .failure(.sessionExpired):
            break
        case .failure(let failure):
            loadMoreFailure = failure
        }
    }

    private func fetch(offset: Int) async -> Result<NotificationPage, APIFailure> {
        do {
            let query = Operations.listNotifications.Input.Query(limit: Self.pageSize, offset: offset)
            switch try await client.listNotifications(.init(query: query)) {
            case .ok(let ok):
                return .success(NotificationPage(try ok.body.json))
            case .unauthorized:
                return .failure(.unauthorized)  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            return .failure(APIFailure(thrown: error))
        }
    }

    /// The session's user changed (docs/app-ios.md §5.1): a logout or another account forgets the history.
    func sessionUserChanged(from previous: User?, to current: User?) {
        if let previous, previous.id != current?.id {
            reset()
        }
    }

    /// Signed out: forget everything. A page still on its way is dropped.
    func reset() {
        generation += 1
        items = []
        nextOffset = nil
        loadState = .idle
        isLoadingMore = false
        loadMoreFailure = nil
    }

    /// A notification planned between two page reads shifts the pages by one: an item seen twice is kept once.
    nonisolated private static func unique(_ items: [NotificationItem]) -> [NotificationItem] {
        var seen = Set<Int64>()
        return items.filter { seen.insert($0.id).inserted }
    }
}
