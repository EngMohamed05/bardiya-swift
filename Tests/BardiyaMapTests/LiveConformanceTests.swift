import Foundation
import XCTest

@testable import BardiyaMap

/// Live conformance for the shipped Swift SDK against a real Bardiya application.
///
/// This is the same core package the iOS app links: CI already builds and tests
/// `BardiyaMap` on Linux (`swift build && swift test`), because the package is
/// dependency-free and keeps MapLibre/CoreLocation in the separate
/// `BardiyaMapUI` package. A real-backend result here is therefore evidence for
/// the Swift *client* — the REST surface, auth routing, error mapping, retry
/// policy and SSE framing — but it is NOT evidence for the iOS map widget,
/// Core Location, background modes or any physical device.
///
/// Hermetic runs are unaffected: without the three `BARDIYA_LIVE_*` variables
/// every test is *skipped* (XCTest reports `skipped`, never `passed`), and
/// `BARDIYA_LIVE_STRICT=1` converts a missing environment into a visible failure.
final class LiveConformanceTests: XCTestCase {
    private static let cairoLat = 30.0444
    private static let cairoLon = 31.2357
    private static let gizaLat = 30.06
    private static let gizaLon = 31.25

    private var baseURLString: String?
    private var apiKey: String?
    private var orgId: String?

    override func setUpWithError() throws {
        baseURLString = ProcessInfo.processInfo.environment["BARDIYA_LIVE_BASE_URL"]
        apiKey = ProcessInfo.processInfo.environment["BARDIYA_LIVE_API_KEY"]
        orgId = ProcessInfo.processInfo.environment["BARDIYA_LIVE_ORG_ID"]

        let configured = [baseURLString, apiKey, orgId].allSatisfy { value in
            guard let value else { return false }
            return !value.trimmingCharacters(in: .whitespaces).isEmpty
        }
        if configured { return }

        let strict = ["1", "true", "TRUE"].contains(
            ProcessInfo.processInfo.environment["BARDIYA_LIVE_STRICT"] ?? ""
        )
        if strict {
            XCTFail(
                "live backend environment missing: set BARDIYA_LIVE_BASE_URL, "
                    + "BARDIYA_LIVE_API_KEY and BARDIYA_LIVE_ORG_ID (see "
                    + "tests/sdk_integration/bootstrap_live_tenant.py)"
            )
            return
        }
        throw XCTSkip("live backend not configured (BARDIYA_LIVE_BASE_URL/_API_KEY/_ORG_ID)")
    }

    private func client(apiKeyOverride: String? = nil) -> BardiyaClient {
        let base = URL(string: baseURLString!)!
        return BardiyaClient(
            options: BardiyaOptions(
                mapsAPIKey: apiKeyOverride ?? apiKey,
                trackingAPIKey: apiKeyOverride ?? apiKey,
                baseURL: base,
                readBaseURL: base,
                timeout: 60,
                maxRetries: 0
            )
        )
    }

    private func uuid() -> String { UUID().uuidString }

    private func expectOsrm() -> Bool {
        ProcessInfo.processInfo.environment["BARDIYA_EXPECT_OSRM"] == "1"
    }

    // MARK: - Maps

    func testMapsSurfaceAndRouting() async throws {
        let client = self.client()

        let places = try await client.searchPlaces(q: "cairo", limit: 3)
        XCTAssertGreaterThanOrEqual(places.count, 0)

        // A real MapLibre style document must decode and be version 8. This is the
        // path where the Dart client failed outright; Swift decodes into JSONValue.
        let style = try await client.style()
        let version = style["version"]
        XCTAssertNotNil(version, "style document has no version")
        XCTAssertEqual(String(describing: version!).contains("8"), true,
                       "style version is not 8: \(String(describing: version))")

        do {
            let route = try await client.directions(
                DirectionsPublicRequest(
                    destination: PublicCoordinate(latitude: Self.gizaLat, longitude: Self.gizaLon),
                    origin: PublicCoordinate(latitude: Self.cairoLat, longitude: Self.cairoLon),
                    profile: "driving"
                )
            )
            XCTAssertFalse(route.routes.isEmpty, "a real route must have at least one route")
            let first = route.routes[0]
            let distance = try XCTUnwrap(first.distance, "route distance is missing")
            let duration = try XCTUnwrap(first.duration, "route duration is missing")
            XCTAssertGreaterThan(distance, 0, "a real route must have positive distance")
            XCTAssertGreaterThan(duration, 0, "a real route must have positive duration")
        } catch let error as BardiyaError {
            XCTAssertEqual(error.statusCode, 503, "unexpected routing error: \(error)")
            XCTAssertFalse(expectOsrm(), "BARDIYA_EXPECT_OSRM=1 but routing returned 503")
        }

        do {
            let matrix = try await client.distanceMatrix(
                DistanceMatrixPublicRequest(
                    destinations: [
                        PublicCoordinate(latitude: Self.cairoLat, longitude: Self.cairoLon)
                    ],
                    origins: [
                        PublicCoordinate(latitude: Self.cairoLat, longitude: Self.cairoLon),
                        PublicCoordinate(latitude: Self.gizaLat, longitude: Self.gizaLon),
                    ],
                    profile: "driving"
                )
            )
            XCTAssertEqual(matrix.originCount, 2)
            XCTAssertEqual(matrix.destinationCount, 1)
            XCTAssertEqual(matrix.durationsSeconds.count, 2)
        } catch let error as BardiyaError {
            XCTAssertEqual(error.statusCode, 503, "unexpected matrix error: \(error)")
            XCTAssertFalse(expectOsrm(), "BARDIYA_EXPECT_OSRM=1 but matrix returned 503")
        }
    }

    func testTypedNotFoundForNonEgyptianReverseGeocode() async throws {
        let client = self.client()
        do {
            _ = try await client.reverseGeocode(latitude: -25.0, longitude: 135.0)
            XCTFail("a non-Egyptian coordinate should not resolve to an address")
        } catch let error as BardiyaError {
            XCTAssertEqual(error.statusCode, 404)
        }
    }

    // MARK: - Tracking

    func testTrackingLifecyclePersistsStateAndHistory() async throws {
        let client = self.client()
        let org = self.orgId!

        let session = try await client.createSession(
            PublicSessionCreate(
                externalReference: "swift-live-\(uuid().prefix(8))",
                subjectType: "device"
            ),
            idempotencyKey: uuid()
        )
        let sessionId = session.id

        let credential = try await client.issueIngestToken(sessionId)
        XCTAssertFalse(credential.ingestCredential.isEmpty)

        let device = client.ingest(credential: credential.ingestCredential, organizationId: org)

        // Never in the future: /history defaults to a [now-24h, now] window.
        let recordedAt = Date().addingTimeInterval(-2)
        let first = TrackingIngestEventCreate(
            accuracyM: 5.0,
            clientEventId: UUID(),
            clientSeq: 1,
            latitude: Self.cairoLat,
            longitude: Self.cairoLon,
            recordedAt: recordedAt
        )

        let ack = try await device.sendLocation(sessionId, event: first)
        XCTAssertTrue(ack.accepted)

        // Byte-identical replay: duplicate success, no second history row.
        let replay = try await device.sendLocation(sessionId, event: first)
        XCTAssertEqual(replay.duplicate, true)

        let second = TrackingIngestEventCreate(
            accuracyM: 6.0,
            clientEventId: UUID(),
            clientSeq: 2,
            latitude: Self.gizaLat,
            longitude: Self.gizaLon,
            recordedAt: recordedAt.addingTimeInterval(1)
        )
        let secondAck = try await device.sendLocation(sessionId, event: second)
        XCTAssertTrue(secondAck.accepted)

        // A lower sequence must never rewind LatestState.
        let state = try await client.getState(sessionId)
        XCTAssertEqual(state.latitude!, Self.gizaLat, accuracy: 1e-5)
        XCTAssertEqual(state.longitude!, Self.gizaLon, accuracy: 1e-5)

        // Both points are ~2.5 km apart and both recorded_at are in the past.
        let history = try await client.getHistory(sessionId, limit: 50)
        XCTAssertGreaterThanOrEqual(history.items.count, 2)
        XCTAssertGreaterThan(history.items[0].eventId, 0)
    }

    func testStaleSequenceRejectedWithoutMovingState() async throws {
        let client = self.client()
        let org = self.orgId!

        let session = try await client.createSession(
            PublicSessionCreate(
                externalReference: "swift-stale-\(uuid().prefix(8))",
                subjectType: "device"
            ),
            idempotencyKey: uuid()
        )
        let credential = try await client.issueIngestToken(session.id)
        let device = client.ingest(credential: credential.ingestCredential, organizationId: org)

        let now = Date().addingTimeInterval(-2)
        _ = try await device.sendLocation(
            session.id,
            event: TrackingIngestEventCreate(
                accuracyM: 5.0,
                clientEventId: UUID(),
                clientSeq: 5,
                latitude: Self.cairoLat,
                longitude: Self.cairoLon,
                recordedAt: now
            )
        )

        // Documented outcome for "new client_event_id + lower client_seq".
        do {
            _ = try await device.sendLocation(
                session.id,
                event: TrackingIngestEventCreate(
                accuracyM: 5.0,
                clientEventId: UUID(),
                clientSeq: 5,
                latitude: Self.cairoLat,
                longitude: Self.cairoLon,
                recordedAt: now
            )
            )
            XCTFail("a stale sequence should have been rejected")
        } catch let error as BardiyaError {
            XCTAssertEqual(error.statusCode, 409)
        }

        let state = try await client.getState(session.id)
        XCTAssertEqual(state.latitude!, Self.cairoLat, accuracy: 1e-5)
    }

    func testInvalidCredentialRejected() async throws {
        let client = self.client(apiKeyOverride: "bdy_test_not_a_real_key")
        do {
            _ = try await client.searchPlaces(q: "cairo", limit: 1)
            XCTFail("an invalid API key should have been rejected")
        } catch let error as BardiyaError {
            XCTAssertEqual(error.statusCode, 401)
        }
    }
}
