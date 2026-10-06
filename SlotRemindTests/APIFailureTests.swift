import APIClient
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@testable import SlotRemind

@Suite("APIFailure")
struct APIFailureTests {
    @Test(
        "maps every server error code and never repeats the server message",
        arguments: [
            (Components.Schemas._Error.codePayload.validation, APIFailure.validation([:])),
            (.unauthorized, .unauthorized),
            (.forbidden, .forbidden),
            (.not_found, .notFound),
            (.overlap, .overlap(nil)),
            (.conflict, .conflict),
            (.rate_limited, .rateLimited),
            (.sync_paused, .syncPaused),
            (.demo_disabled, .demoDisabled),
            (._internal, .serverError),
        ]
    )
    func mapsCodes(code: Components.Schemas._Error.codePayload, expected: APIFailure) {
        let failure = APIFailure(.init(code: code, message: "raw server message with secret-token"))
        #expect(failure == expected)
        #expect(!failure.message.isEmpty)
        #expect(!failure.message.contains("secret-token"))
    }

    @Test("keeps the field details of a validation error")
    func validationDetails() throws {
        let details = try Components.Schemas._Error.detailsPayload(
            additionalProperties: .init(unvalidatedValue: ["times[1].end_minute": "must be > start_minute", "count": 3])
        )
        let failure = APIFailure(.init(code: .validation, message: "validation failed", details: details))
        #expect(failure == .validation(["times[1].end_minute": "must be > start_minute"]))
    }

    @Test("keeps the cell a 409 names, as numbers, and nothing when the details are not three numbers")
    func overlapDetails() throws {
        func overlap(_ details: [String: (any Sendable)?]?) throws -> APIFailure {
            let payload = try details.map {
                try Components.Schemas._Error.detailsPayload(additionalProperties: .init(unvalidatedValue: $0))
            }
            return APIFailure(.init(code: .overlap, message: "a cell overlaps another cell", details: payload))
        }
        let cell = CellTime(weekday: 4, startMinute: 570, endMinute: 690)
        #expect(try overlap(["weekday": 4, "start_minute": 570, "end_minute": 690]) == .overlap(cell))
        #expect(
            try overlap(["weekday": 4.0, "start_minute": 570.0, "end_minute": 690.0]) == .overlap(cell),
            "however the decoder typed the numbers")
        #expect(try overlap(["weekday": 4, "start_minute": 570]) == .overlap(nil), "one short")
        #expect(try overlap(["weekday": "4", "start_minute": 570, "end_minute": 690]) == .overlap(nil), "text")
        #expect(try overlap(["weekday": 4.5, "start_minute": 570, "end_minute": 690]) == .overlap(nil))
        #expect(try overlap([:]) == .overlap(nil))
        #expect(try overlap(nil) == .overlap(nil))
        #expect(APIFailure.overlap(cell).message == APIFailure.overlap(nil).message)
    }

    @Test("the 409 fixture decodes to its cell")
    func overlapFixture() throws {
        let error = try JSONDecoder().decode(Components.Schemas._Error.self, from: Fixtures.data("error-overlap"))
        #expect(APIFailure(error) == .overlap(CellTime(weekday: 4, startMinute: 570, endMinute: 690)))
    }

    struct Other: Error {}

    @Test("classifies what a generated call throws")
    func classifiesThrownErrors() throws {
        func wrapped(_ cause: any Error, status: Int? = nil) -> ClientError {
            ClientError(
                operationID: "getMe",
                operationInput: "input",
                response: status.map { HTTPResponse(status: .init(code: $0)) },
                causeDescription: "test",
                underlyingError: cause
            )
        }
        #expect(APIFailure(thrown: SessionExpiredError()) == .sessionExpired)
        #expect(APIFailure(thrown: wrapped(SessionExpiredError(), status: 401)) == .sessionExpired)
        #expect(APIFailure(thrown: URLError(.timedOut)) == .network)
        #expect(APIFailure(thrown: wrapped(URLError(.notConnectedToInternet))) == .network)
        let decoding = DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "bad json"))
        #expect(APIFailure(thrown: wrapped(decoding, status: 200)) == .unexpectedResponse(status: 200))
        #expect(APIFailure(thrown: Other()) == .unexpectedResponse(status: nil))
    }
}
