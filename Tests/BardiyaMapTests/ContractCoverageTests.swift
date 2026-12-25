import Foundation
import XCTest
@testable import BardiyaMap

/// Contract conformance: every published operation is reachable from Swift.
final class ContractCoverageTests: XCTestCase {
    /// operationId -> a reference to the public entry point.
    ///
    /// `streamSession` is implemented by hand: a generator cannot express an
    /// unbounded SSE body. The two ingest-credential operations live on
    /// `IngestClient`, the only surface a device application should hold.
    private let operations: [String: Any] = [
        "sendLocationWithIngestCredential": IngestClient.sendLocation,
        "sendLocationBatchWithIngestCredential": IngestClient.sendLocationBatch,
        "directions": BardiyaClient.directions,
        "distanceMatrix": BardiyaClient.distanceMatrix,
        "forwardGeocode": BardiyaClient.forwardGeocode,
        "reverseGeocode": BardiyaClient.reverseGeocode,
        "healthLive": BardiyaClient.healthLive,
        "healthReady": BardiyaClient.healthReady,
        "autocompletePlaces": BardiyaClient.autocompletePlaces,
        "searchPlaces": BardiyaClient.searchPlaces,
        "getPlace": BardiyaClient.getPlace,
        "getStyle": BardiyaClient.style,
        "getTile": BardiyaClient.tile,
        "listClientTokens": BardiyaClient.listClientTokens,
        "mintClientToken": BardiyaClient.mintClientToken,
        "revokeClientToken": BardiyaClient.revokeClientToken,
        "sendEvent": BardiyaClient.sendEvent,
        "sendFleetBatch": BardiyaClient.sendFleetBatch,
        "listSessions": BardiyaClient.listSessions,
        "createSession": BardiyaClient.createSession,
        "getSession": BardiyaClient.getSession,
        "endSession": BardiyaClient.endSession,
        "getHistory": BardiyaClient.getHistory,
        "getSessionIntegrity": BardiyaClient.getSessionIntegrity,
        "issueIngestToken": BardiyaClient.issueIngestToken,
        "sendLocation": BardiyaClient.sendLocation,
        "sendLocationBatch": BardiyaClient.sendLocationBatch,
        "getState": BardiyaClient.getState,
        "streamSession": BardiyaClient.streamSession,
        "listSubscriptions": BardiyaClient.listSubscriptions,
        "createSubscription": BardiyaClient.createSubscription,
        "deleteSubscription": BardiyaClient.deleteSubscription,
        "validateAddress": BardiyaClient.validateAddress,
        "listWebhooks": BardiyaClient.listWebhooks,
        "createWebhook": BardiyaClient.createWebhook,
        "deleteWebhook": BardiyaClient.deleteWebhook,
        "getWebhook": BardiyaClient.getWebhook,
        "updateWebhook": BardiyaClient.updateWebhook,
        "listWebhookDeliveries": BardiyaClient.listWebhookDeliveries,
        "retryWebhookDelivery": BardiyaClient.retryWebhookDelivery,
    ]

    func testEveryPublishedOperationIsReachable() throws {
        let baselineURL = try XCTUnwrap(ContractCorpus.baseline, "contract corpus not found")
        let data = try Data(contentsOf: baselineURL)
        let baseline = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let entries = baseline?["operations"] as? [[String: Any]]
        let published = Set((entries ?? []).compactMap { $0["operation_id"] as? String })

        XCTAssertEqual(published.count, 40)
        XCTAssertEqual(Set(operations.keys), published, "the Swift SDK maps exactly the published operations")
    }
}
