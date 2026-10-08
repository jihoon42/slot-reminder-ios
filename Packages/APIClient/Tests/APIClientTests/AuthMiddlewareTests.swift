import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import APIClient

/// Records what the middleware forwards to the transport and how often, with which token, it reported a 401.
actor Recorder {
    var forwarded: HTTPRequest?
    var unauthorizedTokens: [String] = []

    var unauthorizedCalls: Int { unauthorizedTokens.count }

    func forward(_ request: HTTPRequest) { forwarded = request }
    func unauthorized(token: String) { unauthorizedTokens.append(token) }
}

/// One row of the table: the token the store holds, the status the server answers, and what must follow.
struct Case: CustomTestStringConvertible, Sendable {
    let token: String?
    let status: HTTPResponse.Status
    let expectsHeader: Bool
    let expectsSignOut: Bool

    var testDescription: String {
        "token=\(token.map { "\"\($0)\"" } ?? "nil") status=\(status.code) header=\(expectsHeader) signOut=\(expectsSignOut)"
    }
}

@Suite("AuthMiddleware")
struct AuthMiddlewareTests {
    @Test(
        "bearer header and 401 handling",
        arguments: [
            Case(token: "session-token", status: .ok, expectsHeader: true, expectsSignOut: false),
            Case(token: nil, status: .ok, expectsHeader: false, expectsSignOut: false),
            Case(token: "", status: .ok, expectsHeader: false, expectsSignOut: false),
            Case(token: "session-token", status: .unauthorized, expectsHeader: true, expectsSignOut: true),
            Case(token: nil, status: .unauthorized, expectsHeader: false, expectsSignOut: false),
            Case(token: "", status: .unauthorized, expectsHeader: false, expectsSignOut: false),
            Case(token: "session-token", status: .forbidden, expectsHeader: true, expectsSignOut: false),
            Case(token: "session-token", status: .notFound, expectsHeader: true, expectsSignOut: false),
        ]
    )
    func intercept(_ testCase: Case) async throws {
        let baseURL = try #require(URL(string: "https://api.example.com/v1"))
        let recorder = Recorder()
        let middleware = AuthMiddleware(
            token: { testCase.token },
            onUnauthorized: { await recorder.unauthorized(token: $0) }
        )
        let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: "/me")
        let status = testCase.status

        let outcome: Result<HTTPResponse, any Error>
        do {
            let (response, _) = try await middleware.intercept(
                request, body: nil, baseURL: baseURL, operationID: "getMe"
            ) { request, _, _ in
                await recorder.forward(request)
                return (HTTPResponse(status: status), nil)
            }
            outcome = .success(response)
        } catch {
            outcome = .failure(error)
        }

        let forwarded = try #require(await recorder.forwarded)
        let expectedHeader = testCase.expectsHeader ? "Bearer \(testCase.token ?? "")" : nil
        #expect(forwarded.headerFields[.authorization] == expectedHeader)
        #expect(forwarded.path == "/me")

        if testCase.expectsSignOut {
            #expect(await recorder.unauthorizedCalls == 1)
            #expect(await recorder.unauthorizedTokens == [testCase.token ?? ""], "the handler is told which token")
            #expect(throws: SessionExpiredError.self) { try outcome.get() }
        } else {
            #expect(await recorder.unauthorizedCalls == 0)
            #expect(try outcome.get().status == testCase.status)
        }
    }

    @Test(
        "an operation without security is sent without the token, and its 401 is an answer, not an expired session",
        arguments: ["exchangeLoginCode", "demoLogin", "getHealth", "startLogin", "finishLogin", "getFeedCalendar"]
    )
    func publicOperation(operationID: String) async throws {
        let baseURL = try #require(URL(string: "https://api.example.com/v1"))
        let recorder = Recorder()
        let middleware = AuthMiddleware(
            token: { "session-token" },
            onUnauthorized: { await recorder.unauthorized(token: $0) }
        )
        let request = HTTPRequest(method: .post, scheme: nil, authority: nil, path: "/auth/exchange")

        let (response, _) = try await middleware.intercept(
            request, body: nil, baseURL: baseURL, operationID: operationID
        ) { request, _, _ in
            await recorder.forward(request)
            return (HTTPResponse(status: .unauthorized), nil)
        }

        #expect(response.status == .unauthorized)
        #expect(try #require(await recorder.forwarded).headerFields[.authorization] == nil)
        #expect(await recorder.unauthorizedCalls == 0)
    }

    @Test("the public operations are the ones the spec marks security: []")
    func publicOperationsMatchTheSpec() throws {
        let spec = try String(contentsOf: Self.specURL, encoding: .utf8)
        var open: Set<String> = []
        var operationID: String?
        for line in spec.split(separator: "\n", omittingEmptySubsequences: false) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("operationId:") {
                operationID = trimmed.dropFirst("operationId:".count).trimmingCharacters(in: .whitespaces)
            } else if trimmed == "security: []", line.hasPrefix("      "), let operationID {
                open.insert(operationID)
            }
        }
        #expect(open == AuthMiddleware.publicOperations)
    }

    /// `Sources/APIClient/openapi.yaml`, found from this file: the spec is a build input, not a bundled resource.
    static var specURL: URL {
        URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Sources/APIClient/openapi.yaml")
    }

    @Test("the error carries no secret")
    func errorDescriptionIsGeneric() {
        let description = String(describing: SessionExpiredError())
        #expect(description == "The session has expired.")
    }
}
