import Foundation

/// Verifies `X-Bardiya-Webhook-Signature` over the exact bytes received.
///
/// The scheme is shared with the other Bardiya SDKs and matches the delivery
/// worker: `v1=hex(HMAC-SHA256(secret, "<timestamp>." + body))`.
///
/// A re-serialised payload will not verify: JSON key order and spacing change the
/// bytes. Always pass the raw request body.
public enum WebhookSignature {
    /// Maximum accepted age of `X-Bardiya-Webhook-Timestamp`, in seconds.
    public static let maxTimestampAgeSeconds: TimeInterval = 300
    /// Maximum allowed future clock skew, in seconds.
    public static let maxFutureClockSkewSeconds: TimeInterval = 60

    public static func verify(
        secret: String,
        timestamp: Int,
        body: Data,
        signature: String,
        now: Date = Date()
    ) -> Bool {
        guard !secret.isEmpty, !signature.isEmpty else {
            return false
        }

        let nowSeconds = Int(now.timeIntervalSince1970)
        if timestamp > nowSeconds {
            guard timestamp - nowSeconds <= Int(maxFutureClockSkewSeconds) else {
                return false
            }
        } else {
            guard nowSeconds - timestamp <= Int(maxTimestampAgeSeconds) else {
                return false
            }
        }

        guard signature.hasPrefix("v1=") else {
            return false
        }
        let provided = String(signature.dropFirst(3)).lowercased()
        guard provided.count == 64, provided.allSatisfy(\.isHexDigit) else {
            return false
        }

        var message = Data("\(timestamp).".utf8)
        message.append(body)
        let expected = BardiyaCrypto.hex(
            BardiyaCrypto.hmacSHA256(
                key: Array(secret.utf8),
                message: Array(message)
            )
        )

        return constantTimeEquals(expected, provided)
    }

    /// Convenience overload for a UTF-8 body. Prefer the `Data` form.
    public static func verify(
        secret: String,
        timestamp: Int,
        body: String,
        signature: String,
        now: Date = Date()
    ) -> Bool {
        verify(
            secret: secret,
            timestamp: timestamp,
            body: Data(body.utf8),
            signature: signature,
            now: now
        )
    }

    private static func constantTimeEquals(_ lhs: String, _ rhs: String) -> Bool {
        let left = Array(lhs.utf8)
        let right = Array(rhs.utf8)
        guard left.count == right.count else {
            return false
        }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }
}
