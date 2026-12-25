import Foundation
import XCTest
@testable import BardiyaMap

final class MapsTests: XCTestCase {
    func testStyleURLAttachesTheKeyAsQueryParameter() {
        XCTAssertEqual(
            BardiyaMaps.styleURL(mapsAPIKey: "bdy_test_abc").absoluteString,
            "https://api.bardiyamap.com/v1/style.json?api_key=bdy_test_abc"
        )
    }

    func testTrailingSlashInBaseURLNeverDoubles() {
        let base = URL(string: "https://example.test/")!
        XCTAssertEqual(
            BardiyaMaps.styleURL(mapsAPIKey: "k", baseURL: base).absoluteString,
            "https://example.test/v1/style.json?api_key=k"
        )
    }

    func testTileTemplateKeepsPlaceholders() {
        XCTAssertEqual(
            BardiyaMaps.tileURLTemplate(mapsAPIKey: "k", source: "osm"),
            "https://api.bardiyamap.com/v1/tiles/osm/{z}/{x}/{y}?api_key=k"
        )
    }

    func testCoordinatesRejectOutOfRangeValues() {
        XCTAssertNil(BardiyaCoordinate(latitude: 91, longitude: 31))
        XCTAssertNil(BardiyaCoordinate(latitude: 30, longitude: 181))
        XCTAssertEqual(BardiyaCoordinate(latitude: 30.0444, longitude: 31.2357)?.latitude, 30.0444)
    }

    func testGeoJsonCoordinatesKeepLongitudeLatitudeOrder() {
        let route = Route(
            geometry: .dictionary([
                "type": .string("LineString"),
                "coordinates": .array([
                    .array([.double(31.2357), .double(30.0444)]),
                    .array([.double(31.3209), .double(30.0626)]),
                ]),
            ])
        )

        let coordinates = BardiyaMaps.routeCoordinates(route)
        XCTAssertEqual(coordinates.count, 2)
        // Cairo is ~31.24E, 30.04N: GeoJSON is [longitude, latitude].
        XCTAssertEqual(coordinates[0].latitude, 30.0444)
        XCTAssertEqual(coordinates[0].longitude, 31.2357)
        XCTAssertEqual(coordinates[1].latitude, 30.0626)
        XCTAssertEqual(coordinates[1].longitude, 31.3209)
    }

    func testMalformedPositionsAreSkipped() {
        let route = Route(
            geometry: .dictionary([
                "coordinates": .array([
                    .array([.double(31.2357)]),
                    .array([.string("nope"), .double(30.0444)]),
                    .array([.int(31), .int(30)]),
                ])
            ])
        )
        let coordinates = BardiyaMaps.routeCoordinates(route)
        XCTAssertEqual(coordinates.count, 1)
        XCTAssertEqual(coordinates[0].latitude, 30)
    }
}
