import Foundation
import XCTest
@testable import BardiyaMap

/// Contract 1.1.0: `event_id` is `tracking_location_events.id` (BIGINT) and
/// arrives as a JSON number. The shared fixture is the cross-SDK regression
/// corpus for that correction.
final class HistoryFixtureTests: XCTestCase {
    private enum FixtureError: Error {
        case missingBody(String)
    }

    private func fixtureBody(_ name: String) throws -> Data {
        guard let url = ContractCorpus.fixture(name) else {
            throw FixtureError.missingBody(name)
        }
        let raw = try Data(contentsOf: url)
        let fixture = try JSONSerialization.jsonObject(with: raw) as? [String: Any]
        let response = fixture?["response"] as? [String: Any]
        guard let body = response?["body"] else {
            throw FixtureError.missingBody(name)
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    func testPopulatedHistoryDecodesEventIDAsInt64() throws {
        let decoder = CodableHelper().jsonDecoder
        let page = try decoder.decode(HistoryPage.self, from: try fixtureBody("tracking-history-populated.json"))

        XCTAssertEqual(page.items.count, 2)
        XCTAssertEqual(page.items[0].eventId, 1)
        XCTAssertEqual(page.items[1].eventId, 2)
        XCTAssertEqual(MemoryLayout.size(ofValue: page.items[0].eventId), 8)
        XCTAssertTrue(page.hasMore)
        XCTAssertEqual(page.retentionDays, 30)
    }
}
