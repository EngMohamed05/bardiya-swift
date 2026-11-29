import Foundation
import XCTest
@testable import BardiyaMap

final class WebhookSignatureTests: XCTestCase {
    private let secret = "whsec_test"
    private let timestamp = 1_767_225_600
    private let body = #"{"id":"evt_1"}"#
    private let signature = "v1=45b40331de0325606dc5400202ade162460fbe48daf9401adfdcd0d7b4f35470"

    func testDocumentedVectorVerifies() {
        XCTAssertTrue(
            WebhookSignature.verify(
                secret: secret,
                timestamp: timestamp,
                body: body,
                signature: signature,
                now: Date(timeIntervalSince1970: TimeInterval(timestamp))
            )
        )
    }

    func testStaleTimestampIsRejected() {
        XCTAssertFalse(
            WebhookSignature.verify(
                secret: secret,
                timestamp: timestamp,
                body: body,
                signature: signature,
                now: Date(timeIntervalSince1970: TimeInterval(timestamp + 301))
            )
        )
    }

    func testFutureTimestampBeyondSkewIsRejectedAndSharedVectorVerifies() {
        XCTAssertFalse(
            WebhookSignature.verify(
                secret: secret,
                timestamp: timestamp + 61,
                body: body,
                signature: signature,
                now: Date(timeIntervalSince1970: TimeInterval(timestamp))
            )
        )

        let vecSecret = "whsec_bardiya_vector_01"
        let vecTs = 1_700_000_000
        let vecBody = Data(#"{"event":"location","city":"القاهرة","seq":42}"#.utf8)
        let vecSig = "v1=be2fcc0309ab45de7609fbc9bd0987a6adeba49d0d89e909d2f96c0ca7a0da3d"
        XCTAssertTrue(WebhookSignature.verify(secret: vecSecret, timestamp: vecTs, body: vecBody, signature: vecSig, now: Date(timeIntervalSince1970: TimeInterval(vecTs))))
        XCTAssertTrue(WebhookSignature.verify(secret: vecSecret, timestamp: vecTs, body: vecBody, signature: vecSig, now: Date(timeIntervalSince1970: TimeInterval(vecTs - 30))))
        XCTAssertFalse(WebhookSignature.verify(secret: vecSecret, timestamp: vecTs, body: vecBody, signature: vecSig, now: Date(timeIntervalSince1970: TimeInterval(vecTs - 61))))
        XCTAssertTrue(WebhookSignature.verify(secret: vecSecret, timestamp: vecTs, body: vecBody, signature: vecSig, now: Date(timeIntervalSince1970: TimeInterval(vecTs + 300))))
        XCTAssertFalse(WebhookSignature.verify(secret: vecSecret, timestamp: vecTs, body: vecBody, signature: vecSig, now: Date(timeIntervalSince1970: TimeInterval(vecTs + 301))))
    }

    func testReSerialisedBodyIsRejected() {
        XCTAssertFalse(
            WebhookSignature.verify(
                secret: secret,
                timestamp: timestamp,
                body: #"{"id": "evt_1"}"#,
                signature: signature,
                now: Date(timeIntervalSince1970: TimeInterval(timestamp))
            )
        )
    }

    func testSignatureWithoutPrefixIsRejected() {
        XCTAssertFalse(
            WebhookSignature.verify(
                secret: secret,
                timestamp: timestamp,
                body: body,
                signature: String(signature.dropFirst(3)),
                now: Date(timeIntervalSince1970: TimeInterval(timestamp))
            )
        )
    }

    func testMalformedInputIsRejectedWithoutThrowing() {
        let now = Date(timeIntervalSince1970: TimeInterval(timestamp))
        XCTAssertFalse(WebhookSignature.verify(secret: secret, timestamp: timestamp, body: body, signature: "v1=zz", now: now))
        XCTAssertFalse(WebhookSignature.verify(secret: secret, timestamp: timestamp, body: body, signature: "", now: now))
        XCTAssertFalse(WebhookSignature.verify(secret: "", timestamp: timestamp, body: body, signature: signature, now: now))
    }

    func testSha256KnownVector() {
        XCTAssertEqual(
            BardiyaCrypto.hex(BardiyaCrypto.sha256(Array("abc".utf8))),
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        )
    }
}
