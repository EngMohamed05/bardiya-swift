import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Entry point for the Bardiya Map Swift SDK.
///
/// Two credential families are kept apart: maps calls send `X-API-Key`, tracking
/// calls send `Authorization: Bearer`. Tracking GET reads are routed to the read
/// plane automatically, and every failure surfaces as `BardiyaError`.
///
/// ```swift
/// let client = BardiyaClient { options in
///     options.mapsAPIKey = ProcessInfo.processInfo.environment["BARDIYA_MAPS_KEY"]
///     options.trackingAPIKey = ProcessInfo.processInfo.environment["BARDIYA_TRACKING_KEY"]
/// }
///
/// let places = try await client.searchPlaces(q: "coffee", latitude: 30.0444, longitude: 31.2357)
/// ```
public final class BardiyaClient: @unchecked Sendable {
    public let options: BardiyaOptions
    /// Configuration bound to the Maps credential. Exposed so advanced callers
    /// can use the generated APIs directly without losing authentication.
    public let mapsConfiguration: BardiyaMapAPIConfiguration
    /// Configuration bound to the Tracking credential.
    public let trackingConfiguration: BardiyaMapAPIConfiguration

    private let streamConfiguration: URLSessionConfiguration
    private let requestBuilderFactory: BardiyaURLSessionRequestBuilderFactory
    private let trackingAPIKey: String?

    public init(
        options: BardiyaOptions = BardiyaOptions(),
        protocolClasses: [AnyClass]? = nil
    ) {
        self.options = options

        let factory = BardiyaURLSessionRequestBuilderFactory(
            timeout: options.timeout,
            protocolClasses: protocolClasses
        )
        self.requestBuilderFactory = factory

        let interceptor = BardiyaInterceptor(
            baseURL: options.baseURL,
            readBaseURL: options.readPlaneEnabled ? options.readBaseURL : nil,
            timeout: options.timeout,
            maxRetries: options.maxRetries,
            baseDelay: options.retryBaseDelay,
            maxRetryAfter: options.maxRetryAfter,
            retryPostComputations: options.retryPostComputations
        )

        var mapsHeaders = ["User-Agent": options.userAgent]
        if let key = options.mapsAPIKey, !key.isEmpty {
            mapsHeaders["X-API-Key"] = key
        }
        var trackingHeaders = ["User-Agent": options.userAgent]
        if let key = options.trackingAPIKey, !key.isEmpty {
            trackingHeaders["Authorization"] = "Bearer \(key)"
        }

        let basePath = options.baseURL.absoluteString
        mapsConfiguration = BardiyaMapAPIConfiguration(
            basePath: basePath,
            customHeaders: mapsHeaders,
            requestBuilderFactory: factory,
            apiResponseQueue: .global(),
            interceptor: interceptor
        )
        trackingConfiguration = BardiyaMapAPIConfiguration(
            basePath: basePath,
            customHeaders: trackingHeaders,
            requestBuilderFactory: factory,
            apiResponseQueue: .global(),
            interceptor: interceptor
        )

        let streamConfiguration = URLSessionConfiguration.default
        streamConfiguration.timeoutIntervalForRequest = 300
        streamConfiguration.timeoutIntervalForResource = .greatestFiniteMagnitude
        streamConfiguration.httpAdditionalHeaders = trackingHeaders
        if let protocolClasses, !protocolClasses.isEmpty {
            streamConfiguration.protocolClasses = protocolClasses
        }
        self.streamConfiguration = streamConfiguration

        trackingAPIKey = options.trackingAPIKey
    }

    /// Builds a client with a mutable options value.
    public static func create(
        _ configure: (inout BardiyaOptions) -> Void = { _ in }
    ) -> BardiyaClient {
        var options = BardiyaOptions()
        configure(&options)
        return BardiyaClient(options: options)
    }

    // MARK: - Maps

    public func searchPlaces(
        q: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        radiusM: Int? = nil,
        category: String? = nil,
        bbox: String? = nil,
        limit: Int? = nil,
        language: String? = nil
    ) async throws -> PlaceSearchResponse {
        try await translate {
            try await PlacesAPI.searchPlaces(
                q: q,
                latitude: latitude,
                longitude: longitude,
                radiusM: radiusM,
                category: category,
                bbox: bbox,
                limit: limit,
                language: language,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func autocompletePlaces(
        q: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        radiusM: Int? = nil,
        limit: Int? = nil,
        language: String? = nil
    ) async throws -> AutocompleteResponse {
        try await translate {
            try await PlacesAPI.autocompletePlaces(
                q: q,
                latitude: latitude,
                longitude: longitude,
                radiusM: radiusM,
                limit: limit,
                language: language,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func getPlace(placeId: String) async throws -> PlaceDetails {
        try await translate {
            try await PlacesAPI.getPlace(
                placeId: placeId,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func forwardGeocode(
        address: String,
        latitude: Double? = nil,
        longitude: Double? = nil,
        radiusM: Int? = nil,
        limit: Int? = nil,
        language: String? = nil
    ) async throws -> GeocodeResponse {
        try await translate {
            try await GeocodingAPI.forwardGeocode(
                address: address,
                latitude: latitude,
                longitude: longitude,
                radiusM: radiusM,
                limit: limit,
                language: language,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func reverseGeocode(
        latitude: Double,
        longitude: Double,
        nearbyLimit: Int? = nil,
        language: String? = nil
    ) async throws -> ReverseGeocodeResponse {
        try await translate {
            try await GeocodingAPI.reverseGeocode(
                latitude: latitude,
                longitude: longitude,
                nearbyLimit: nearbyLimit,
                language: language,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func directions(
        _ request: DirectionsPublicRequest,
        idempotencyKey: String? = nil
    ) async throws -> DirectionsResponse {
        try await translate {
            try await DirectionsAPI.directions(
                directionsPublicRequest: request,
                idempotencyKey: idempotencyKey,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func distanceMatrix(
        _ request: DistanceMatrixPublicRequest,
        idempotencyKey: String? = nil
    ) async throws -> DistanceMatrixResponse {
        try await translate {
            try await DistanceMatrixAPI.distanceMatrix(
                distanceMatrixPublicRequest: request,
                idempotencyKey: idempotencyKey,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func validateAddress(
        _ request: AddressValidationPublicRequest,
        idempotencyKey: String? = nil
    ) async throws -> AddressValidationResponse {
        try await translate {
            try await AddressValidationAPI.validateAddress(
                addressValidationPublicRequest: request,
                idempotencyKey: idempotencyKey,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    /// The MapLibre style document. Prefer `BardiyaMaps.styleURL` for a renderer:
    /// it attaches the key as `api_key`.
    public func style() async throws -> [String: JSONValue] {
        try await translate {
            try await MapsAPI.getStyle(apiConfiguration: self.mapsConfiguration)
        }
    }

    public func tile(source: String, z: String, x: String, y: String) async throws -> URL? {
        try await translate {
            try await MapsAPI.getTile(
                source: source,
                z: z,
                x: x,
                y: y,
                apiConfiguration: self.mapsConfiguration
            )
        }
    }

    public func healthLive() async throws -> HealthLiveResponse {
        try await translate {
            try await HealthAPI.healthLive(apiConfiguration: self.mapsConfiguration)
        }
    }

    public func healthReady() async throws -> HealthReadyResponse {
        try await translate {
            try await HealthAPI.healthReady(apiConfiguration: self.mapsConfiguration)
        }
    }

    // MARK: - Tracking

    public func createSession(
        _ request: PublicSessionCreate,
        idempotencyKey: String? = nil
    ) async throws -> PublicSessionResponse {
        try await translate {
            try await TrackingAPI.createSession(
                publicSessionCreate: request,
                idempotencyKey: idempotencyKey,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func endSession(
        _ sessionId: UUID,
        idempotencyKey: String? = nil
    ) async throws -> PublicSessionResponse {
        try await translate {
            try await TrackingAPI.endSession(
                sessionId: sessionId,
                idempotencyKey: idempotencyKey,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func getSession(_ sessionId: UUID) async throws -> PublicSessionResponse {
        try await translate {
            try await TrackingAPI.getSession(
                sessionId: sessionId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func listSessions(
        limit: Int? = nil,
        cursor: String? = nil,
        status: String? = nil,
        externalReference: String? = nil,
        subjectType: String? = nil
    ) async throws -> PublicSessionListResponse {
        try await translate {
            try await TrackingAPI.listSessions(
                limit: limit,
                cursor: cursor,
                status: status,
                externalReference: externalReference,
                subjectType: subjectType,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func getHistory(
        _ sessionId: UUID,
        from: String? = nil,
        to: String? = nil,
        limit: Int? = nil,
        cursor: String? = nil
    ) async throws -> HistoryPage {
        try await translate {
            try await TrackingAPI.getHistory(
                sessionId: sessionId,
                from: from,
                to: to,
                limit: limit,
                cursor: cursor,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func getSessionIntegrity(
        _ sessionId: UUID,
        includeRoadMatch: Bool? = nil,
        eventsLimit: Int? = nil
    ) async throws -> PublicSessionIntegrityReport {
        try await translate {
            try await TrackingAPI.getSessionIntegrity(
                sessionId: sessionId,
                includeRoadMatch: includeRoadMatch,
                eventsLimit: eventsLimit,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func getState(_ sessionId: UUID) async throws -> PublicStateResponse {
        try await translate {
            try await TrackingAPI.getState(
                sessionId: sessionId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func sendEvent(
        _ request: PublicIngestBySubjectCreate
    ) async throws -> TrackingIngestResponse {
        try await translate {
            try await TrackingAPI.sendEvent(
                publicIngestBySubjectCreate: request,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func sendFleetBatch(
        _ request: TrackingFleetBatchIngestRequest
    ) async throws -> TrackingFleetBatchIngestResponse {
        try await translate {
            try await TrackingAPI.sendFleetBatch(
                trackingFleetBatchIngestRequest: request,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func sendLocation(
        _ sessionId: UUID,
        event: TrackingIngestEventCreate
    ) async throws -> TrackingIngestResponse {
        try await translate {
            try await TrackingAPI.sendLocation(
                sessionId: sessionId,
                trackingIngestEventCreate: event,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func sendLocationBatch(
        _ sessionId: UUID,
        batch: TrackingBatchIngestRequest
    ) async throws -> TrackingBatchIngestResponse {
        try await translate {
            try await TrackingAPI.sendLocationBatch(
                sessionId: sessionId,
                trackingBatchIngestRequest: batch,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    // MARK: - Client tokens

    public func issueIngestToken(_ sessionId: UUID) async throws -> TrackingCredentialResponse {
        try await translate {
            try await ClientTokensAPI.issueIngestToken(
                sessionId: sessionId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func listClientTokens(limit: Int? = nil) async throws -> ClientTokenList {
        try await translate {
            try await ClientTokensAPI.listClientTokens(
                limit: limit,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func mintClientToken(
        _ request: PublicClientTokenMintRequest
    ) async throws -> ClientTokenMinted {
        try await translate {
            try await ClientTokensAPI.mintClientToken(
                publicClientTokenMintRequest: request,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func revokeClientToken(_ tokenId: UUID) async throws {
        try await translate {
            try await ClientTokensAPI.revokeClientToken(
                tokenId: tokenId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    // MARK: - Subscriptions

    public func listSubscriptions(limit: Int? = nil) async throws -> SubscriptionList {
        try await translate {
            try await SubscriptionsAPI.listSubscriptions(
                limit: limit,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func createSubscription(
        _ request: PublicSubscriptionCreate
    ) async throws -> Subscription {
        try await translate {
            try await SubscriptionsAPI.createSubscription(
                publicSubscriptionCreate: request,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func deleteSubscription(_ subscriptionId: UUID) async throws {
        try await translate {
            try await SubscriptionsAPI.deleteSubscription(
                subscriptionId: subscriptionId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    // MARK: - Webhooks

    public func listWebhooks(limit: Int? = nil, cursor: String? = nil) async throws -> WebhookListResponse {
        try await translate {
            try await WebhooksAPI.listWebhooks(
                limit: limit,
                cursor: cursor,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func createWebhook(_ request: WebhookCreate) async throws -> WebhookResponse {
        try await translate {
            try await WebhooksAPI.createWebhook(
                webhookCreate: request,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func getWebhook(_ endpointId: UUID) async throws -> WebhookResponse {
        try await translate {
            try await WebhooksAPI.getWebhook(
                endpointId: endpointId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func updateWebhook(
        _ endpointId: UUID,
        update: WebhookUpdate
    ) async throws -> WebhookResponse {
        try await translate {
            try await WebhooksAPI.updateWebhook(
                endpointId: endpointId,
                webhookUpdate: update,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func deleteWebhook(_ endpointId: UUID) async throws -> WebhookResponse {
        try await translate {
            try await WebhooksAPI.deleteWebhook(
                endpointId: endpointId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func listWebhookDeliveries(
        _ endpointId: UUID,
        limit: Int? = nil,
        cursor: String? = nil
    ) async throws -> WebhookDeliveryListResponse {
        try await translate {
            try await WebhooksAPI.listWebhookDeliveries(
                endpointId: endpointId,
                limit: limit,
                cursor: cursor,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    public func retryWebhookDelivery(
        _ endpointId: UUID,
        deliveryId: UUID
    ) async throws -> WebhookDeliveryResponse {
        try await translate {
            try await WebhooksAPI.retryWebhookDelivery(
                endpointId: endpointId,
                deliveryId: deliveryId,
                apiConfiguration: self.trackingConfiguration
            )
        }
    }

    // MARK: - Realtime and ingest

    /// Live events for one session. Cancelling the consuming task closes the
    /// HTTP stream. The platform does not support `Last-Event-ID` resume:
    /// reconnect and re-read the snapshot.
    ///
    /// Throws when the client has no tracking credential: a stream without one
    /// could only fail later, as a silent empty sequence.
    public func streamSession(_ sessionId: UUID) throws -> TrackingStream {
        guard let key = trackingAPIKey, !key.isEmpty else {
            throw BardiyaError(
                statusCode: 0,
                code: "missing_credential",
                message: "streamSession needs a tracking API key; pass trackingAPIKey in BardiyaOptions."
            )
        }

        let root = options.baseURL.absoluteString
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let path = "\(root)/v1/tracking/sessions/\(sessionId.uuidString.lowercased())/stream"
        guard let url = URL(string: path) else {
            throw BardiyaError(
                statusCode: 0,
                code: "invalid_url",
                message: "The base URL cannot form a stream URL: \(options.baseURL)."
            )
        }
        var request = URLRequest(url: url)
        request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        request.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        return TrackingStream(configuration: streamConfiguration, request: request)
    }

    /// Device-scoped ingest. The credential is issued by a backend with
    /// `issueIngestToken` and can only ingest into its own session: it is the
    /// only tracking credential that belongs in a mobile application.
    public func ingest(credential: String, organizationId: String) -> IngestClient {
        IngestClient(
            basePath: options.baseURL.absoluteString,
            credential: credential,
            organizationId: organizationId,
            userAgent: options.userAgent,
            timeout: options.timeout,
            maxRetries: options.maxRetries,
            retryBaseDelay: options.retryBaseDelay,
            maxRetryAfter: options.maxRetryAfter,
            requestBuilderFactory: requestBuilderFactory
        )
    }

    /// Verifies `X-Bardiya-Webhook-Signature` over the exact body bytes.
    public static func verifyWebhookSignature(
        secret: String,
        timestamp: Int,
        body: Data,
        signature: String,
        now: Date = Date()
    ) -> Bool {
        WebhookSignature.verify(
            secret: secret,
            timestamp: timestamp,
            body: body,
            signature: signature,
            now: now
        )
    }

    /// True when a `/v1/directions` response used the straight-line degraded fallback.
    public static func isDegradedDirections(_ response: DirectionsResponse) -> Bool {
        response.engine == "postgis-road-snap-haversine-v1"
    }

    private func translate<T>(_ operation: () async throws -> T) async throws -> T {
        do {
            return try await operation()
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let failure as ErrorResponse {
            throw BardiyaError(failure)
        } catch {
            throw BardiyaError(
                statusCode: 0,
                code: "transport_error",
                message: "The request failed at the transport layer: \(error.localizedDescription)",
                causeDescription: error.localizedDescription
            )
        }
    }
}
