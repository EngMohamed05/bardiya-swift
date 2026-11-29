import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import BardiyaMap

final class ErrorAndRetryTests: XCTestCase {
    private func response(
        _ status: Int,
        headers: [String: String] = [:]
    ) -> HTTPURLResponse {
        HTTPURLResponse(
            url: URL(string: "https://api.test/v1/places/search")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: headers
        )!
    }

    func testErrorEnvelopeIsParsed() {
        let body = Data(
            #"{"error":{"code":"session_not_found","message":"No such session.","details":{"session_id":"abc"}}}"#.utf8
        )
        let failure = BardiyaError(
            ErrorResponse.error(
                404,
                body,
                response(404, headers: ["X-Bardiya-Request-Id": "req_header"]),
                URLError(.badServerResponse)
            )
        )

        XCTAssertEqual(failure.statusCode, 404)
        XCTAssertEqual(failure.code, "session_not_found")
        XCTAssertEqual(failure.message, "No such session.")
        XCTAssertEqual(failure.requestId, "req_header")
        XCTAssertEqual(failure.details["session_id"], "abc")
        XCTAssertFalse(failure.isRetryable)
    }

    func testRetryAfterIsParsed() {
        let failure = BardiyaError(
            ErrorResponse.error(
                429,
                Data(#"{"error":{"code":"rate_limited","message":"Slow down."}}"#.utf8),
                response(429, headers: ["Retry-After": "7"]),
                URLError(.badServerResponse)
            )
        )
        XCTAssertEqual(failure.retryAfterSeconds, 7)
        XCTAssertTrue(failure.isRetryable)
    }

    func testTerminalSandboxExhaustionIsNotRetryable() {
        let failure = BardiyaError(
            ErrorResponse.error(
                429,
                Data(#"{"error":{"code":"sandbox_exhausted","message":"No credits."}}"#.utf8),
                response(429, headers: ["X-Free-Sandbox-Credits-Remaining": "0"]),
                URLError(.badServerResponse)
            )
        )
        XCTAssertTrue(failure.isTerminalSandboxExhaustion)
        XCTAssertFalse(failure.isRetryable)
    }

    func testTransportFailureIsRetryable() {
        let failure = BardiyaError(
            ErrorResponse.error(415, nil, nil, URLError(.cannotConnectToHost))
        )
        XCTAssertEqual(failure.statusCode, 0)
        XCTAssertEqual(failure.code, "transport_error")
        XCTAssertTrue(failure.isRetryable)
    }

    func testOnlySafeOperationsAreRetried() {
        XCTAssertTrue(BardiyaRetryPolicy.isRetryableOperation(method: "GET", path: "/v1/places/search", hasIdempotencyKey: false))
        XCTAssertTrue(BardiyaRetryPolicy.isRetryableOperation(method: "HEAD", path: "/v1/health", hasIdempotencyKey: false))
        XCTAssertFalse(BardiyaRetryPolicy.isRetryableOperation(method: "POST", path: "/v1/directions", hasIdempotencyKey: false))
        XCTAssertFalse(BardiyaRetryPolicy.isRetryableOperation(method: "POST", path: "/v1/directions", hasIdempotencyKey: false, retryPostComputations: true))
        XCTAssertTrue(BardiyaRetryPolicy.isRetryableOperation(method: "POST", path: "/v1/directions", hasIdempotencyKey: true, retryPostComputations: true))
        XCTAssertFalse(BardiyaRetryPolicy.isRetryableOperation(method: "POST", path: "/v1/directions", hasIdempotencyKey: true))
        XCTAssertFalse(BardiyaRetryPolicy.isRetryableOperation(method: "POST", path: "/v1/tracking/sessions", hasIdempotencyKey: true))
        XCTAssertFalse(BardiyaRetryPolicy.isRetryableOperation(method: "POST", path: "/v1/tracking/sessions", hasIdempotencyKey: false))
        XCTAssertFalse(BardiyaRetryPolicy.isRetryableOperation(method: "DELETE", path: "/v1/webhooks/1", hasIdempotencyKey: false))
    }

    func testRateLimitHeadersAndBillingPlaneRefusalAndDegradedAndMatrixNulls() throws {
        let failure = BardiyaError(
            ErrorResponse.error(
                402,
                Data(#"{"error":{"code":"payment_required","message":"No balance"}}"#.utf8),
                response(402, headers: [
                    "X-RateLimit-Limit": "100",
                    "X-RateLimit-Remaining": "99",
                    "X-RateLimit-Reset": "60",
                ]),
                URLError(.badServerResponse)
            )
        )
        XCTAssertTrue(failure.isPaymentRequired)
        XCTAssertEqual(failure.rateLimitLimit, 100)
        XCTAssertEqual(failure.rateLimitRemaining, 99)
        XCTAssertEqual(failure.rateLimitResetSeconds, 60)

        XCTAssertTrue(
            BardiyaRetryPolicy.isBillingPlaneRefusal(
                statusCode: 409,
                billingPlaneHeader: "write",
                body: Data(#"{"error":{"code":"write_plane_required"}}"#.utf8)
            )
        )
        XCTAssertTrue(
            BardiyaRetryPolicy.isBillingPlaneRefusal(
                statusCode: 429,
                billingPlaneHeader: "write",
                body: Data(#"{"error":{"code":"free_sandbox_write_plane_required"}}"#.utf8)
            )
        )

        let degraded = DirectionsResponse(
            code: .ok,
            engine: "postgis-road-snap-haversine-v1",
            profile: .driving,
            routes: [],
            waypoints: []
        )
        XCTAssertTrue(BardiyaClient.isDegradedDirections(degraded))

        let matrixJson = Data(#"{"origin_count":2,"destination_count":3,"distances_meters":[[100.0,null,300.0],[null,200.0,400.0]],"durations_seconds":[[10.0,null,30.0],[null,20.0,40.0]],"per_cell_errors":[{"origin_index":0,"destination_index":1,"code":"no_route","message":"No route"}]}"#.utf8)
        let matrix = try JSONDecoder().decode(DistanceMatrixResponse.self, from: matrixJson)
        XCTAssertEqual(matrix.originCount, 2)
        XCTAssertEqual(matrix.destinationCount, 3)
        XCTAssertNil(matrix.distancesMeters[0][1])
        XCTAssertEqual(matrix.perCellErrors?.first?.code, "no_route")
    }

    func testReadPlanePaths() {
        XCTAssertTrue(BardiyaRetryPolicy.shouldUseReadPlane(method: "GET", path: "/v1/tracking/sessions/abc"))
        XCTAssertTrue(BardiyaRetryPolicy.shouldUseReadPlane(method: "GET", path: "/v1/tracking/subscriptions"))
        XCTAssertTrue(BardiyaRetryPolicy.shouldUseReadPlane(method: "GET", path: "/v1/webhooks/1/deliveries"))
        XCTAssertFalse(BardiyaRetryPolicy.shouldUseReadPlane(method: "GET", path: "/v1/places/search"))
        // The locations route shares the sessions prefix but is a write.
        XCTAssertTrue(BardiyaRetryPolicy.isReadPlanePath("/v1/tracking/sessions/abc/locations"))
        XCTAssertFalse(BardiyaRetryPolicy.shouldUseReadPlane(method: "POST", path: "/v1/tracking/sessions/abc/locations"))
        XCTAssertFalse(BardiyaRetryPolicy.shouldUseReadPlane(method: "POST", path: "/v1/tracking/sessions"))
    }

    func testDelayUsesRetryAfterCappedAndJitter() {
        XCTAssertEqual(
            BardiyaRetryPolicy.delay(attempt: 0, retryAfterSeconds: 90, baseDelay: 0.25, maxRetryAfter: 30),
            30
        )
        XCTAssertEqual(
            BardiyaRetryPolicy.delay(
                attempt: 2,
                retryAfterSeconds: nil,
                baseDelay: 0.25,
                maxRetryAfter: 30,
                randomUnit: { 1 }
            ),
            1.0
        )
        XCTAssertEqual(
            BardiyaRetryPolicy.delay(
                attempt: 2,
                retryAfterSeconds: nil,
                baseDelay: 0.25,
                maxRetryAfter: 30,
                randomUnit: { 0 }
            ),
            0
        )
    }

    func testRetryAfterHttpDateIsAccepted() {
        let future = Date().addingTimeInterval(12)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        let parsed = BardiyaRetryPolicy.retryAfterSeconds(formatter.string(from: future))
        XCTAssertNotNil(parsed)
        XCTAssertTrue((11...12).contains(parsed ?? -1), "parsed \(String(describing: parsed))")
    }
}
