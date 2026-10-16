import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import APIClient

/// A notification of a kind the generated enum does not know is let through (docs/app-ios.md §4): its `kind`
/// becomes the stand-in and the original word is kept in `data`; everything the app knows, other operations and
/// bodies that are not a page are passed on as they came.
@Suite("UnknownKindMiddleware")
struct UnknownKindMiddlewareTests {
    static let page = """
        {"items":[{"id":1,"kind":"eval_reminder","title":"a","body":"b","data":{"evaluation_id":7},"status":"sent",\
        "scheduled_for":"2026-10-07T06:00:00Z","created_at":"2026-10-06T06:00:00Z"},\
        {"id":2,"kind":"weekly_report","title":"Your week","body":"3 evaluations","status":"sent",\
        "scheduled_for":"2026-10-07T05:00:00Z","created_at":"2026-10-06T05:00:00Z"},\
        {"id":3,"kind":"exam_moved","title":"Exam moved","body":"Exam Rank 02 now starts at 15:30",\
        "data":{"exam_id":-1},"status":"pending","scheduled_for":"2026-10-07T04:00:00Z",\
        "created_at":"2026-10-06T04:00:00Z"}],"next_offset":3}
        """

    static func items(_ data: Data) throws -> [[String: Any]] {
        let page = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        return try #require(page["items"] as? [[String: Any]])
    }

    @Test("an unknown kind is replaced by the stand-in and kept under the mark; a known one is left alone")
    func rewrite() throws {
        let data = try #require(UnknownKindMiddleware.rewritten(Data(Self.page.utf8)))
        let items = try Self.items(data)
        #expect(items.map { $0["kind"] as? String } == ["eval_reminder", "daily_digest", "daily_digest"])
        #expect((items[0]["data"] as? [String: Any])?["app_unknown_kind"] == nil)
        #expect((items[0]["data"] as? [String: Any])?["evaluation_id"] as? Int == 7)
        #expect((items[1]["data"] as? [String: Any])?["app_unknown_kind"] as? String == "weekly_report")
        #expect((items[2]["data"] as? [String: Any])?["app_unknown_kind"] as? String == "exam_moved")
        #expect((items[2]["data"] as? [String: Any])?["exam_id"] as? Int == -1, "the rest of data stays")
        #expect(items[1]["title"] as? String == "Your week")
        let page = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(page["next_offset"] as? Int == 3)
    }

    @Test("every kind of the generated enum is known, and the stand-in is one of them")
    func knownKinds() {
        #expect(UnknownKindMiddleware.knownKinds.contains("exam_slot_open"))
        #expect(UnknownKindMiddleware.knownKinds.contains(UnknownKindMiddleware.standIn))
        #expect(UnknownKindMiddleware.knownKinds.count == 11)
    }

    @Test(
        "nothing to change, or not a page: nil",
        arguments: [
            #"{"items":[{"id":1,"kind":"eval_reminder"}]}"#, #"{"items":[]}"#, #"{"items":[{"id":1}]}"#, "[]",
            "not json", #"{"kind":"weekly_report"}"#,
        ]
    )
    func untouched(json: String) {
        #expect(UnknownKindMiddleware.rewritten(Data(json.utf8)) == nil)
    }

    @Test("only a 200 of listNotifications is read; other operations and statuses pass through as they came")
    func intercept() async throws {
        let baseURL = try #require(URL(string: "https://api.example.com/v1"))
        let middleware = UnknownKindMiddleware()
        let request = HTTPRequest(method: .get, scheme: nil, authority: nil, path: "/me/notifications")
        func send(operationID: String, status: HTTPResponse.Status) async throws -> Data {
            let (_, body) = try await middleware.intercept(
                request, body: nil, baseURL: baseURL, operationID: operationID
            ) { _, _, _ in
                (HTTPResponse(status: status), HTTPBody(Data(Self.page.utf8)))
            }
            return try await Data(collecting: try #require(body), upTo: 1 << 20)
        }
        let rewritten = try await send(operationID: "listNotifications", status: .ok)
        #expect(
            try Self.items(rewritten).map { $0["kind"] as? String } == [
                "eval_reminder", "daily_digest", "daily_digest",
            ])
        #expect(try await send(operationID: "listNotifications", status: .badRequest) == Data(Self.page.utf8))
        #expect(try await send(operationID: "getAgenda", status: .ok) == Data(Self.page.utf8))
        let (_, none) = try await middleware.intercept(
            request, body: nil, baseURL: baseURL, operationID: "listNotifications"
        ) { _, _, _ in
            (HTTPResponse(status: .ok), nil)
        }
        #expect(none == nil)
    }
}
