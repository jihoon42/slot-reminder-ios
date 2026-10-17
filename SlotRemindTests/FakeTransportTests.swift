import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

/// The tests' scripted server (docs/app-ios.md §9): answers in the order asked, and answers held for an operation
/// that reach it whichever request comes first — what `HomeStore`'s two reads at once need.
@Suite("FakeTransport")
struct FakeTransportTests {
    /// The status the transport answers a GET of `path` with, as the client would ask for `operationID`.
    static func status(of transport: FakeTransport, operationID: String, path: String) async throws -> Int {
        let request = HTTPRequest(method: .get, scheme: "https", authority: "api.example.com", path: path)
        let baseURL = try #require(URL(string: "https://api.example.com/v1"))
        let (response, _) = try await transport.send(request, body: nil, baseURL: baseURL, operationID: operationID)
        return response.status.code
    }

    /// Whether the transport has nothing left for a request of `operationID`.
    static func refuses(_ transport: FakeTransport, operationID: String, path: String) async -> Bool {
        do {
            _ = try await status(of: transport, operationID: operationID, path: path)
            return false
        } catch is FakeTransport.Failure {
            return true
        } catch {
            return false
        }
    }

    @Test("answers scripted for no operation go out in the order asked, then nothing")
    func inOrder() async throws {
        let transport = FakeTransport([.status(201), .status(202)])
        let first = try await Self.status(of: transport, operationID: "a", path: "/a")
        #expect(first == 201)
        let second = try await Self.status(of: transport, operationID: "b", path: "/b")
        #expect(second == 202)
        #expect(await Self.refuses(transport, operationID: "c", path: "/c"))
    }

    @Test("an answer held for an operation goes to that operation whichever request comes first")
    func byOperation() async throws {
        let transport = FakeTransport([
            .forOperation("getLogtime", .status(200)), .forOperation("listExams", .status(204)),
        ])
        let exams = try await Self.status(of: transport, operationID: "listExams", path: "/me/exams")
        #expect(exams == 204)
        let logtime = try await Self.status(of: transport, operationID: "getLogtime", path: "/me/logtime")
        #expect(logtime == 200)
        #expect(await Self.refuses(transport, operationID: "getLogtime", path: "/me/logtime"))
    }

    @Test("an answer for no operation serves any request; one held for another operation waits")
    func heldAndPlain() async throws {
        let transport = FakeTransport([.forOperation("listExams", .status(204)), .status(201)])
        let plain = try await Self.status(of: transport, operationID: "getLogtime", path: "/me/logtime")
        #expect(plain == 201)
        #expect(await Self.refuses(transport, operationID: "getLogtime", path: "/me/logtime"))
        let held = try await Self.status(of: transport, operationID: "listExams", path: "/me/exams")
        #expect(held == 204)
        let recorded = await transport.recorded.map { $0.path ?? "" }
        #expect(recorded == ["/me/logtime", "/me/logtime", "/me/exams"], "every request is recorded, refused or not")
    }
}
