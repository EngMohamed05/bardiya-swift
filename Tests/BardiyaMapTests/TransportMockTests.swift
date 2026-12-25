import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import BardiyaMap

private final class MockTransportProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    nonisolated(unsafe) static var recordedRequests: [URLRequest] = []
    static let lock = NSLock()

    static func reset(_ handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        defer { lock.unlock() }
        recordedRequests = []
        self.handler = handler
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        MockTransportProtocol.lock.lock()
        MockTransportProtocol.recordedRequests.append(request)
        let fn = MockTransportProtocol.handler
        MockTransportProtocol.lock.unlock()

        guard let fn else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try fn(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class TransportMockTests: XCTestCase {
    func testTimeoutAppliedAndRetrySucceedsOn503() async throws {
        var calls = 0
        MockTransportProtocol.reset { request in
            calls += 1
            let url = request.url!
            if calls == 1 {
                let resp = HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
                return (resp, Data("{\"error\":{\"code\":\"upstream_unavailable\"}}".utf8))
            }
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            return (resp, Data("{\"query\":\"cairo\",\"count\":0,\"results\":[]}".utf8))
        }

        let options = BardiyaOptions(
            mapsAPIKey: "maps-test",
            baseURL: URL(string: "https://mock.bardiyamap.test")!,
            timeout: 7.5,
            maxRetries: 2,
            retryBaseDelay: 0.01
        )
        let client = BardiyaClient(options: options, protocolClasses: [MockTransportProtocol.self])
        let res = try await client.searchPlaces(q: "cairo")
        XCTAssertEqual(res.count, 0)
        XCTAssertEqual(calls, 2)
        XCTAssertEqual(MockTransportProtocol.recordedRequests.first?.timeoutInterval, 7.5)
    }

    func testDirectionsDeserializesEncodedPolylineAndGeoJson() async throws {
        MockTransportProtocol.reset { request in
            let url = request.url!
            let resp = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["Content-Type": "application/json"])!
            let body = """
            {"code":"Ok","profile":"driving","routes":[{"distance":1200.0,"duration":90.0,"geometry":"_p~iF~ps|U_ulLnnqC","legs":[]}],"waypoints":[]}
            """
            return (resp, Data(body.utf8))
        }

        let options = BardiyaOptions(
            mapsAPIKey: "maps-test",
            baseURL: URL(string: "https://mock.bardiyamap.test")!,
            maxRetries: 0
        )
        let client = BardiyaClient(options: options, protocolClasses: [MockTransportProtocol.self])
        let req = DirectionsPublicRequest(
            destination: PublicCoordinate(latitude: 30.0500, longitude: 31.2400),
            geometries: "polyline",
            origin: PublicCoordinate(latitude: 30.0444, longitude: 31.2357)
        )
        let res = try await client.directions(req)
        XCTAssertEqual(res.routes.count, 1)
        if case let .string(poly)? = res.routes[0].geometry {
            XCTAssertEqual(poly, "_p~iF~ps|U_ulLnnqC")
        } else {
            XCTFail("Expected encoded polyline string in Route.geometry")
        }
    }

    func testSessionIntegrityStaysOnCorePlane() {
        XCTAssertFalse(
            BardiyaRetryPolicy.shouldUseReadPlane(
                method: "GET",
                path: "/v1/tracking/sessions/11111111-1111-1111-1111-111111111111/integrity"
            )
        )
        XCTAssertTrue(
            BardiyaRetryPolicy.shouldUseReadPlane(
                method: "GET",
                path: "/v1/tracking/sessions/11111111-1111-1111-1111-111111111111/history"
            )
        )
    }
}
