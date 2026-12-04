import Foundation

/// The map area that shows a whole great circle route, including across the date line.
public struct RouteRegion: Sendable {
    /// Points along the route, longitudes continuing past ±180 rather than wrapping.
    public let path: [Coordinate]
    public let center: Coordinate
    public let latitudeSpan: Double
    public let longitudeSpan: Double

    public init(from: Coordinate, to: Coordinate) {
        var path = from.greatCircle(to: to)
        for index in path.indices.dropFirst() {
            while path[index].longitude - path[index - 1].longitude > 180 { path[index].longitude -= 360 }
            while path[index].longitude - path[index - 1].longitude < -180 { path[index].longitude += 360 }
        }
        self.path = path
        let latitudes = path.map(\.latitude)
        let longitudes = path.map(\.longitude)
        let south = latitudes.min() ?? from.latitude
        let north = latitudes.max() ?? from.latitude
        let west = longitudes.min() ?? from.longitude
        let east = longitudes.max() ?? from.longitude
        var middle = (west + east) / 2
        if middle > 180 { middle -= 360 }
        if middle < -180 { middle += 360 }
        center = Coordinate(latitude: (south + north) / 2, longitude: middle)
        // Room around the ends, and never closer than a small city.
        latitudeSpan = min(max((north - south) * 1.4, 1), 150)
        longitudeSpan = min(max((east - west) * 1.4, 1), 340)
    }
}
