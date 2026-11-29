import Foundation
import XCTest
@testable import BardiyaMap

final class SseParserTests: XCTestCase {
    func testParsesEventIdAndData() {
        var parser = SseParser()
        XCTAssertNil(parser.consume("event: snapshot"))
        XCTAssertNil(parser.consume(#"data: {"session_id":"s"}"#))
        let frame = parser.consume("")
        XCTAssertEqual(frame?.type, "snapshot")
        XCTAssertEqual(frame?.data, #"{"session_id":"s"}"#)
        XCTAssertNil(frame?.id)
    }

    func testMultiLineDataIsJoinedWithNewlines() {
        var parser = SseParser()
        _ = parser.consume("event: location")
        _ = parser.consume("id: s:7")
        _ = parser.consume(#"data: {"latitude":30.044437,"#)
        _ = parser.consume(#"data: "longitude":31.235701}"#)
        let frame = parser.consume("")
        XCTAssertEqual(frame?.type, "location")
        XCTAssertEqual(frame?.id, "s:7")
        XCTAssertEqual(frame?.data, "{\"latitude\":30.044437,\n\"longitude\":31.235701}")
        XCTAssertEqual(frame?.jsonObject()?["latitude"] as? Double, 30.044437)
    }

    func testCommentsAndUnknownFieldsAreIgnored() {
        var parser = SseParser()
        XCTAssertNil(parser.consume(": keep-alive"))
        XCTAssertNil(parser.consume("retry: 1000"))
        XCTAssertNil(parser.consume("data: x"))
        XCTAssertEqual(parser.consume("")?.data, "x")
    }

    func testBlankLineWithoutDataDispatchesNothing() {
        var parser = SseParser()
        XCTAssertNil(parser.consume(""))
        XCTAssertNil(parser.consume("event: heartbeat"))
        XCTAssertNil(parser.consume(""))
        XCTAssertNil(parser.finish())
    }

    func testTrailingEventIsDispatchedAtEof() {
        var parser = SseParser()
        _ = parser.consume("event: closed")
        _ = parser.consume("data: {}")
        XCTAssertEqual(parser.finish()?.type, "closed")
        XCTAssertNil(parser.finish())
    }
}
