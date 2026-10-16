import APIClient
import Foundation
import Observation
import OpenAPIRuntime

/// What the Home tab shows (docs/app-ios.md §4 "Home", §6): this month's logtime and the exams the user is
/// registered for, read together when the tab is entered, pulled down, brought back to the foreground, or a push
/// about an exam arrives. The two calls go out at once and are waited for together; one failing does not take
/// the other's answer away, and what was loaded before stays through a failure. Nothing is kept on disk. 401s
/// never reach this class: the middleware signs the session out and the call is simply abandoned.
@MainActor
@Observable
final class HomeStore {
    enum LoadState: Equatable, Sendable {
        case idle
        case loading
        case loaded
        /// One of the two reads failed; `logtime` and `exams` are what was loaded, before or now.
        case failed(APIFailure)
    }

    /// How far ahead exams are asked for: as far as the server's mirror reaches (60 days), under the range cap.
    nonisolated static let examDays = 60

    private(set) var logtime: LogtimeMonth?
    private(set) var exams: ExamList?
    private(set) var loadState: LoadState = .idle

    @ObservationIgnored private let client: Client
    @ObservationIgnored private let now: @Sendable () -> Date
    @ObservationIgnored private let timeZone: @Sendable () -> TimeZone
    /// Bumped by `reset()`; a load that outlives it drops its results.
    @ObservationIgnored private var generation = 0

    /// - Parameters:
    ///   - now: the clock; tests pin it.
    ///   - timeZone: the display zone, where today begins for the exam range; `TimeZone.current` in the app.
    init(
        client: Client, now: @escaping @Sendable () -> Date = { Date() },
        timeZone: @escaping @Sendable () -> TimeZone = { .current }
    ) {
        self.client = client
        self.now = now
        self.timeZone = timeZone
    }

    /// The exams read so far: what `Router` looks in before asking the server.
    var examsOnHand: [Exam] {
        exams?.items ?? []
    }

    /// The first load of this session is over, with or without an answer: a tapped exam notification waits for
    /// this before it is resolved (docs/app-ios.md §5.3).
    var isFirstLoadOver: Bool {
        switch loadState {
        case .loaded, .failed: true
        case .idle, .loading: false
        }
    }

    /// `[today 00:00, +60 days)` in the display zone: the exams asked for.
    nonisolated static func examRange(now: Date, timeZone: TimeZone) -> Range<Date> {
        let from = TimeRules.startOfDay(now, in: timeZone)
        return from..<TimeRules.day(from, offsetBy: examDays, in: timeZone)
    }

    /// Both reads at once. A failure keeps what was loaded before; the session having expired leaves `.idle`.
    func load() async {
        let generation = generation
        loadState = .loading
        // The two reads run as child tasks of their own, off the main actor: they take the client and the range
        // as values and nothing of `self`.
        let client = self.client
        let range = Self.examRange(now: now(), timeZone: timeZone())
        async let logtimeOutcome = Self.fetchLogtime(client: client)
        async let examsOutcome = Self.fetchExams(client: client, range: range)
        let outcomes = await (logtime: logtimeOutcome, exams: examsOutcome)
        guard self.generation == generation else { return }
        var failures: [APIFailure] = []
        switch outcomes.logtime {
        case .success(let month): logtime = month
        case .failure(let failure): failures.append(failure)
        }
        switch outcomes.exams {
        case .success(let list): exams = list
        case .failure(let failure): failures.append(failure)
        }
        if failures.contains(.sessionExpired) {
            loadState = .idle
        } else if let failure = failures.first {
            loadState = .failed(failure)
        } else {
            loadState = .loaded
        }
    }

    nonisolated private static func fetchLogtime(client: Client) async -> Result<LogtimeMonth, APIFailure> {
        do {
            switch try await client.getLogtime(.init()) {
            case .ok(let ok):
                guard let month = LogtimeMonth(try ok.body.json) else {
                    return .failure(.unexpectedResponse(status: 200))
                }
                return .success(month)
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                return .failure(.unauthorized)  // unreachable with a token: the middleware throws instead
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            return .failure(APIFailure(thrown: error))
        }
    }

    nonisolated private static func fetchExams(client: Client, range: Range<Date>) async -> Result<ExamList, APIFailure>
    {
        do {
            let query = Operations.listExams.Input.Query(from: range.lowerBound, to: range.upperBound)
            switch try await client.listExams(.init(query: query)) {
            case .ok(let ok):
                return .success(ExamList(try ok.body.json))
            case .badRequest(let badRequest):
                return .failure(APIFailure(try badRequest.body.json))
            case .unauthorized:
                return .failure(.unauthorized)
            case .undocumented(let status, _):
                return .failure(APIFailure.unexpected(status: status))
            }
        } catch {
            return .failure(APIFailure(thrown: error))
        }
    }

    /// The session's user changed (docs/app-ios.md §5.1): a logout or another account forgets what was loaded.
    func sessionUserChanged(from previous: User?, to current: User?) {
        if let previous, previous.id != current?.id {
            reset()
        }
    }

    /// Signed out: forget everything. A load still running drops its results.
    func reset() {
        generation += 1
        logtime = nil
        exams = nil
        loadState = .idle
    }
}
