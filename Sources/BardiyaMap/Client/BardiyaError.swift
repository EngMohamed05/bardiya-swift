import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The single typed failure raised by the Bardiya Map Swift SDK.
///
/// The generated transport throws `ErrorResponse`; every public facade method
/// translates that into this type so callers never have to switch on a generated
/// enum or decode an error envelope themselves.
public struct BardiyaError: Error, Sendable, CustomStringConvertible, Equatable {
    /// HTTP status, or `0` when the request failed before a response arrived.
    public let statusCode: Int
    /// Stable machine-readable code, e.g. `rate_limited` or `http_503`.
    public let code: String
    public let message: String
    /// `X-Bardiya-Request-Id`; include it when reporting a problem.
    public let requestId: String?
    public let details: [String: String]
    public let retryAfterSeconds: Int?
    /// A 429 with zero lifetime sandbox credits and no `Retry-After` never refills.
    public let isTerminalSandboxExhaustion: Bool
    public let rateLimitLimit: Int?
    public let rateLimitRemaining: Int?
    public let rateLimitResetSeconds: Int?
    /// Description of the underlying transport or decoding failure, when any.
    public let causeDescription: String?

    public var isPaymentRequired: Bool { statusCode == 402 }
    public var isAuthError: Bool { statusCode == 401 || statusCode == 403 }

    public var description: String {
        var text = "BardiyaError(status: \(statusCode), code: \(code), message: \(message)"
        if let requestId {
            text += ", requestId: \(requestId)"
        }
        return text + ")"
    }

    /// Whether repeating the same request may succeed later.
    ///
    /// Transport failures are retryable. A terminal sandbox exhaustion is not:
    /// the lifetime balance never refills. Retry is still the caller's decision;
    /// the SDK only performs it automatically for safe operations.
    public var isRetryable: Bool {
        if statusCode == 0 {
            return true
        }
        let transient = [408, 425, 429, 500, 502, 503, 504].contains(statusCode)
        return transient && !(statusCode == 429 && isTerminalSandboxExhaustion)
    }

    public init(
        statusCode: Int,
        code: String,
        message: String,
        requestId: String? = nil,
        details: [String: String] = [:],
        retryAfterSeconds: Int? = nil,
        isTerminalSandboxExhaustion: Bool = false,
        rateLimitLimit: Int? = nil,
        rateLimitRemaining: Int? = nil,
        rateLimitResetSeconds: Int? = nil,
        causeDescription: String? = nil
    ) {
        self.statusCode = statusCode
        self.code = code
        self.message = message
        self.requestId = requestId
        self.details = details
        self.retryAfterSeconds = retryAfterSeconds
        self.isTerminalSandboxExhaustion = isTerminalSandboxExhaustion
        self.rateLimitLimit = rateLimitLimit
        self.rateLimitRemaining = rateLimitRemaining
        self.rateLimitResetSeconds = rateLimitResetSeconds
        self.causeDescription = causeDescription
    }

    /// Translates the generated transport failure.
    public init(_ failure: ErrorResponse) {
        let statusCode: Int
        let data: Data?
        let response: URLResponse?
        let underlying: Error
        switch failure {
        case let .error(code, body, httpResponse, cause):
            statusCode = code
            data = body
            response = httpResponse
            underlying = cause
        }

        let http = response as? HTTPURLResponse
        if http == nil && data == nil {
            self.init(
                statusCode: 0,
                code: "transport_error",
                message: "The request failed at the transport layer: \(underlying.localizedDescription)",
                causeDescription: underlying.localizedDescription
            )
            return
        }

        var code = "http_\(statusCode)"
        var message = "Bardiya request failed with status \(statusCode)."
        var requestId = http?.value(forHTTPHeaderField: "X-Bardiya-Request-Id")
        var details: [String: String] = [:]

        if let data, !data.isEmpty,
           let object = try? JSONSerialization.jsonObject(with: data),
           let decoded = object as? [String: Any],
           let envelope = decoded["error"] as? [String: Any] {
            if let value = envelope["code"] as? String {
                code = value
            }
            if let value = envelope["message"] as? String {
                message = value
            }
            if requestId == nil, let value = envelope["request_id"] as? String {
                requestId = value
            }
            if let rawDetails = envelope["details"] as? [String: Any] {
                for (key, value) in rawDetails {
                    if let text = value as? String {
                        details[key] = text
                    } else if let flag = value as? Bool {
                        details[key] = flag ? "true" : "false"
                    } else if let number = value as? NSNumber {
                        details[key] = number.stringValue
                    } else if JSONSerialization.isValidJSONObject(value),
                              let encoded = try? JSONSerialization.data(withJSONObject: value),
                              let text = String(data: encoded, encoding: .utf8) {
                        details[key] = text
                    }
                }
            }
        }

        let retryAfter = http.flatMap { header in
            BardiyaRetryPolicy.retryAfterSeconds(
                header.value(forHTTPHeaderField: "Retry-After")
            )
        }
        let credits = http?.value(forHTTPHeaderField: "X-Free-Sandbox-Credits-Remaining")
        let terminal = statusCode == 429
            && retryAfter == nil
            && credits?.trimmingCharacters(in: .whitespaces) == "0"
        let rlLimit = http?.value(forHTTPHeaderField: "X-RateLimit-Limit").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let rlRemaining = http?.value(forHTTPHeaderField: "X-RateLimit-Remaining").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        let rlReset = http?.value(forHTTPHeaderField: "X-RateLimit-Reset").flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }

        self.init(
            statusCode: statusCode,
            code: code,
            message: message,
            requestId: requestId,
            details: details,
            retryAfterSeconds: retryAfter,
            isTerminalSandboxExhaustion: terminal,
            rateLimitLimit: rlLimit,
            rateLimitRemaining: rlRemaining,
            rateLimitResetSeconds: rlReset,
            causeDescription: underlying.localizedDescription
        )
    }
}
