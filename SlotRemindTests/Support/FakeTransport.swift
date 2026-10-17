import Foundation
import HTTPTypes
import OpenAPIRuntime

/// A scripted server (docs/app-ios.md §9): every request pops the next response, and what was sent is recorded.
/// Reads that go out at once (`HomeStore.load`) reach it in either order, so their answers are scripted for an
/// operation (`forOperation`): a request takes the first answer scripted for its own operation, or the first
/// scripted for none; an answer scripted for another operation waits for that one.
actor FakeTransport: ClientTransport {
    enum Scripted: Sendable {
        /// A JSON body from `SlotRemindTests/Fixtures/<fixture>.json`.
        case json(status: Int, fixture: String)
        /// A status with no body (204, or a 401 whose body the caller never reads).
        case status(Int)
        /// No response at all: the transport throws `URLError`.
        case networkFailure
        /// `response`, but only to a request of `operationID` (the spec's operationId, "getLogtime").
        indirect case forOperation(_ operationID: String, _ response: Scripted)
    }

    struct Recorded: Sendable {
        let method: HTTPRequest.Method
        let path: String?
        let authorization: String?
        let body: Data?
    }

    enum Failure: Error {
        case unexpectedRequest(operationID: String)
    }

    private var responses: [Scripted]
    private(set) var recorded: [Recorded] = []

    init(_ responses: [Scripted]) {
        self.responses = responses
    }

    func send(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var data: Data?
        if let body {
            data = try await Data(collecting: body, upTo: 1 << 20)
        }
        recorded.append(
            Recorded(
                method: request.method,
                path: request.path,
                authorization: request.headerFields[.authorization],
                body: data
            )
        )
        guard let index = nextIndex(for: operationID) else {
            throw Failure.unexpectedRequest(operationID: operationID)
        }
        return try serve(responses.remove(at: index))
    }

    /// The answer for a request of `operationID`: the first scripted for it, else the first scripted for no
    /// operation in particular. One scripted for another operation is left for that one.
    private func nextIndex(for operationID: String) -> Int? {
        responses.firstIndex { scripted in
            if case .forOperation(let scriptedFor, _) = scripted {
                return scriptedFor == operationID
            }
            return true
        }
    }

    private func serve(_ scripted: Scripted) throws -> (HTTPResponse, HTTPBody?) {
        switch scripted {
        case .forOperation(_, let response):
            return try serve(response)
        case .networkFailure:
            throw URLError(.notConnectedToInternet)
        case .status(let code):
            return (HTTPResponse(status: .init(code: code)), nil)
        case .json(let code, let fixture):
            var response = HTTPResponse(status: .init(code: code))
            response.headerFields[.contentType] = "application/json"
            return (response, HTTPBody(try Fixtures.data(fixture)))
        }
    }
}
