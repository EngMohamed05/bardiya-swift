import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Device-scoped tracking ingest.
///
/// Built from a short-lived ingest credential issued by a backend, plus the
/// organization the credential belongs to. The credential authorizes ingest into
/// its own session only: it cannot read history, list sessions or change
/// lifecycle state. This is the credential shape a mobile application may hold.
public struct IngestClient: Sendable {
    private let configuration: BardiyaMapAPIConfiguration
    private let organizationId: String

    init(
        basePath: String,
        credential: String,
        organizationId: String,
        userAgent: String,
        timeout: TimeInterval = 15,
        maxRetries: Int,
        retryBaseDelay: TimeInterval,
        maxRetryAfter: TimeInterval,
        requestBuilderFactory: RequestBuilderFactory = URLSessionRequestBuilderFactory()
    ) {
        self.organizationId = organizationId
        let interceptor = BardiyaInterceptor(
            readBaseURL: nil,
            timeout: timeout,
            maxRetries: maxRetries,
            baseDelay: retryBaseDelay,
            maxRetryAfter: maxRetryAfter
        )
        configuration = BardiyaMapAPIConfiguration(
            basePath: basePath,
            customHeaders: [
                "User-Agent": userAgent,
                "Authorization": "Bearer \(credential)",
            ],
            requestBuilderFactory: requestBuilderFactory,
            apiResponseQueue: .global(),
            interceptor: interceptor
        )
    }

    /// Sends one location or heartbeat event. Replays are safe: the platform
    /// deduplicates on `client_event_id`.
    public func sendLocation(
        _ sessionId: UUID,
        event: TrackingIngestEventCreate
    ) async throws -> TrackingIngestResponse {
        do {
            return try await TrackingAPI.sendLocationWithIngestCredential(
                sessionId: sessionId,
                trackingIngestEventCreate: event,
                xTrackingOrganizationId: organizationId,
                apiConfiguration: configuration
            )
        } catch {
            throw BardiyaError(error)
        }
    }

    /// Sends a batch; every event is charged against the same session quota.
    public func sendLocationBatch(
        _ sessionId: UUID,
        batch: TrackingBatchIngestRequest
    ) async throws -> TrackingBatchIngestResponse {
        do {
            return try await TrackingAPI.sendLocationBatchWithIngestCredential(
                sessionId: sessionId,
                trackingBatchIngestRequest: batch,
                xTrackingOrganizationId: organizationId,
                apiConfiguration: configuration
            )
        } catch {
            throw BardiyaError(error)
        }
    }
}
