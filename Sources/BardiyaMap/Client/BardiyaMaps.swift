import Foundation

/// A WGS84 coordinate pair. Longitude and latitude are never reordered.
public struct BardiyaCoordinate: Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double

    public init?(latitude: Double, longitude: Double) {
        guard (-90...90).contains(latitude), (-180...180).contains(longitude) else {
            return nil
        }
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// Map URLs and GeoJSON conversion.
public enum BardiyaMaps {
    /// The MapLibre style document, with the Maps key attached as `api_key`.
    ///
    /// MapLibre cannot attach an `X-API-Key` header to style and tile requests,
    /// so the platform accepts the key as a query parameter on those two
    /// endpoints only. A Maps key is an organization credential: use a restricted
    /// key for public maps and never put a Tracking key in a map URL.
    public static func styleURL(
        mapsAPIKey: String,
        baseURL: URL = BardiyaOptions.defaultBaseURL
    ) -> URL {
        let root = baseURL.absoluteString.trimmingCharacters(
            in: CharacterSet(charactersIn: "/")
        )
        var components = URLComponents(string: "\(root)/v1/style.json")!
        components.queryItems = [URLQueryItem(name: "api_key", value: mapsAPIKey)]
        return components.url!
    }

    /// A `{z}/{x}/{y}` tile URL template for a source declared by the style
    /// (`osm`, `overture`, ...). MapLibre expands the placeholders.
    public static func tileURLTemplate(
        mapsAPIKey: String,
        source: String,
        baseURL: URL = BardiyaOptions.defaultBaseURL
    ) -> String {
        let encodedSource = source.addingPercentEncoding(
            withAllowedCharacters: .urlPathAllowed
        ) ?? source
        let encodedKey = mapsAPIKey.addingPercentEncoding(
            withAllowedCharacters: .urlQueryAllowed
        ) ?? mapsAPIKey
        let root = baseURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return "\(root)/v1/tiles/\(encodedSource)/{z}/{x}/{y}?api_key=\(encodedKey)"
    }

    /// Route geometry as coordinates.
    ///
    /// The platform returns GeoJSON, where a position is `[longitude, latitude]`.
    /// This is the one place the order is swapped into `BardiyaCoordinate`, so no
    /// renderer ever has to guess. Malformed positions are skipped.
    public static func routeCoordinates(_ route: Route) -> [BardiyaCoordinate] {
        guard
            case let .dictionary(geometry)? = route.geometry,
            case let .array(positions)? = geometry["coordinates"]
        else {
            return []
        }

        var coordinates: [BardiyaCoordinate] = []
        coordinates.reserveCapacity(positions.count)
        for position in positions {
            guard
                case let .array(pair) = position,
                pair.count >= 2,
                let longitude = number(pair[0]),
                let latitude = number(pair[1]),
                let coordinate = BardiyaCoordinate(latitude: latitude, longitude: longitude)
            else {
                continue
            }
            coordinates.append(coordinate)
        }
        return coordinates
    }

    private static func number(_ value: JSONValue) -> Double? {
        switch value {
        case let .double(value):
            return value
        case let .int(value):
            return Double(value)
        default:
            return nil
        }
    }
}
