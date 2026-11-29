import Foundation

/// Configuration for `BardiyaClient`.
public struct BardiyaOptions: Sendable {
    public static let defaultBaseURL = URL(string: "https://api.bardiyamap.com")!
    public static let defaultReadBaseURL = URL(string: "https://read-api.bardiyamap.com")!

    /// Maps credential: places, geocoding, directions, distance matrix,
    /// validate-address, style and tiles.
    public var mapsAPIKey: String?
    /// Tracking credential: `/v1/tracking` and `/v1/webhooks`. Never ship this in
    /// an application bundle; mint a short-lived ingest credential instead.
    public var trackingAPIKey: String?
    public var baseURL: URL
    public var readBaseURL: URL
    /// Route tracking GET reads to the read plane. Enabled by default.
    public var readPlaneEnabled: Bool
    /// Allow automatic retries on chargeable POST computations. Defaults to false.
    /// A replay also requires an Idempotency-Key and is attempted only after an
    /// ambiguous transport failure; an HTTP error response is final. The server
    /// ledger is flag-gated off in production, so no exactly-once guarantee is
    /// claimed.
    public var retryPostComputations: Bool
    public var timeout: TimeInterval
    public var maxRetries: Int
    public var retryBaseDelay: TimeInterval
    public var maxRetryAfter: TimeInterval
    public var userAgent: String

    public init(
        mapsAPIKey: String? = nil,
        trackingAPIKey: String? = nil,
        baseURL: URL? = nil,
        readBaseURL: URL? = nil,
        readPlaneEnabled: Bool = true,
        retryPostComputations: Bool = false,
        timeout: TimeInterval = 15,
        maxRetries: Int = 2,
        retryBaseDelay: TimeInterval = 0.25,
        maxRetryAfter: TimeInterval = 30,
        userAgent: String = "bardiya-map-swift/0.1.0"
    ) {
        self.mapsAPIKey = mapsAPIKey
        self.trackingAPIKey = trackingAPIKey
        self.baseURL = baseURL ?? BardiyaOptions.defaultBaseURL
        // An explicit baseURL is a deployment target: reads must not silently
        // keep pointing at the production read plane when the caller moved the
        // client to staging or a local stack. An explicit readBaseURL wins.
        self.readBaseURL = readBaseURL ?? baseURL ?? BardiyaOptions.defaultReadBaseURL
        self.readPlaneEnabled = readPlaneEnabled
        self.retryPostComputations = retryPostComputations
        self.timeout = timeout
        self.maxRetries = maxRetries
        self.retryBaseDelay = retryBaseDelay
        self.maxRetryAfter = maxRetryAfter
        self.userAgent = userAgent
    }
}
