import Foundation
import HTTPTypes
import OpenAPIRuntime

/// A scripted server (docs/app-ios.md §9): every request pops the next response, and what was sent is recorded.
actor FakeTransport: ClientTransport {
    enum Scripted: Sendable {
        /// A JSON body from `SlotRemindTests/Fixtures/<fixture>.json`.
        case json(status: Int, fixture: String)
        /// A status with no body (204, or a 401 whose body the caller never reads).
        case status(Int)
        /// No response at all: the transport throws `URLError`.
        case networkFailure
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
        guard !responses.isEmpty else { throw Failure.unexpectedRequest(operationID: operationID) }
        switch responses.removeFirst() {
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
