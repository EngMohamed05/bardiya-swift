import Foundation

/// Retry and routing rules shared by the transport interceptor and the tests.
public enum BardiyaRetryPolicy {
    /// POST operations that only compute a result and are safe to repeat.
    public static let idempotentPostPaths: Set<String> = [
        "/v1/directions",
        "/v1/distance-matrix",
        "/v1/validate-address",
    ]

    /// GET reads served by the read plane.
    public static let readPlanePathPrefixes: [String] = [
        "/v1/tracking/sessions",
        "/v1/tracking/subscriptions",
        "/v1/tracking/client-tokens",
        "/v1/webhooks",
    ]

    public static let transientStatuses: Set<Int> = [408, 425, 429, 500, 502, 503, 504]

    /// Only GET/HEAD and read-only POST computations may be replayed. A
    /// computation additionally requires an `Idempotency-Key` and the explicit
    /// `retryPostComputations` opt-in, and is replayed only after an ambiguous
    /// transport failure. The server-side idempotency ledger is flag-gated off
    /// in production, so no exactly-once guarantee is claimed.
    public static func isRetryableOperation(
        method: String,
        path: String,
        hasIdempotencyKey: Bool = false,
        retryPostComputations: Bool = false
    ) -> Bool {
        let verb = method.uppercased()
        if verb == "GET" || verb == "HEAD" {
            return true
        }
        return retryPostComputations
            && hasIdempotencyKey
            && verb == "POST"
            && idempotentPostPaths.contains(path)
    }

    public static func isBillingPlaneRefusal(
        statusCode: Int,
        billingPlaneHeader: String?,
        body: Data?
    ) -> Bool {
        guard statusCode == 409 || statusCode == 429 else {
            return false
        }
        guard billingPlaneHeader?.trimmingCharacters(in: .whitespaces).lowercased() == "write" else {
            return false
        }
        let expectedCode = statusCode == 409
            ? "write_plane_required"
            : "free_sandbox_write_plane_required"
        guard let body, !body.isEmpty,
              let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any],
              let error = object["error"] as? [String: Any],
              let code = error["code"] as? String else {
            return false
        }
        return code == expectedCode
    }

    public static func isReadPlanePath(_ path: String) -> Bool {
        readPlanePathPrefixes.contains { path.hasPrefix($0) }
    }

    /// The full read-plane rule: only GET/HEAD on a read prefix (not streams or shift integrity) are rewritten.
    public static func shouldUseReadPlane(method: String, path: String) -> Bool {
        let verb = method.uppercased()
        return (verb == "GET" || verb == "HEAD")
            && isReadPlanePath(path)
            && !path.hasSuffix("/stream")
            && !path.hasSuffix("/integrity")
    }

    public static func isTransient(_ statusCode: Int) -> Bool {
        transientStatuses.contains(statusCode)
    }

    /// `Retry-After` in seconds. Accepts delay-seconds or an HTTP-date.
    public static func retryAfterSeconds(_ raw: String?) -> Int? {
        guard let raw else {
            return nil
        }
        let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if value.isEmpty {
            return nil
        }
        if let seconds = Int(value) {
            return max(0, seconds)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: value) else {
            return nil
        }
        return max(0, Int(date.timeIntervalSinceNow.rounded(.down)))
    }

    /// Full-jitter exponential backoff, or the server's `Retry-After` capped by
    /// `maxRetryAfter`. `attempt` is zero-based.
    public static func delay(
        attempt: Int,
        retryAfterSeconds: Int?,
        baseDelay: TimeInterval,
        maxRetryAfter: TimeInterval,
        randomUnit: () -> Double = { Double.random(in: 0...1) }
    ) -> TimeInterval {
        if let retryAfterSeconds {
            return min(TimeInterval(retryAfterSeconds), maxRetryAfter)
        }
        let ceiling = baseDelay * pow(2, Double(max(0, attempt)))
        if ceiling <= 0 {
            return 0
        }
        return ceiling * min(max(randomUnit(), 0), 1)
    }
}
