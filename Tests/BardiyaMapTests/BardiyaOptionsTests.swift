import XCTest
@testable import BardiyaMap

/// A staging or local client must not silently keep reading the production
/// read plane when only `baseURL` is set.
final class BardiyaOptionsTests: XCTestCase {
    func testAnExplicitBaseURLAlsoSelectsTheReadPlane() throws {
        let staging = try XCTUnwrap(URL(string: "https://staging.example"))
        let read = try XCTUnwrap(URL(string: "https://read.staging.example"))

        XCTAssertEqual(BardiyaOptions(baseURL: staging).readBaseURL, staging)
        XCTAssertEqual(BardiyaOptions().readBaseURL, BardiyaOptions.defaultReadBaseURL)
        XCTAssertEqual(
            BardiyaOptions(baseURL: staging, readBaseURL: read).readBaseURL,
            read
        )
    }
}
