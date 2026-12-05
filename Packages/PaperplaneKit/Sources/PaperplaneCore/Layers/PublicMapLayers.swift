import Foundation

/// aviationweather.gov for observations and SIGMETs, the FAA's open data for airspace, and NOAA's radar and
/// satellite pictures. Free US government data.
public struct PublicMapLayers: MapLayerSource {
    private let weather: HTTPClient
    private let faa: HTTPClient

    private let imagery: HTTPClient

    public init(weather: HTTPClient? = nil, faa: HTTPClient? = nil, imagery: HTTPClient? = nil) {
        self.imagery = imagery ?? HTTPClient(limiter: RateLimiter(minimumInterval: 0.2), cacheTTL: 300)
        self.weather = weather ?? HTTPClient(limiter: RateLimiter(minimumInterval: 1), cacheTTL: 300)
        self.faa = faa ?? HTTPClient(limiter: RateLimiter(minimumInterval: 1), cacheTTL: 3600)
    }

    public func boundaries(in region: BoundingBox) async throws -> [ControlBoundary] {
        var found: [ControlBoundary] = []
        for box in region.splitAtAntimeridian {
            let url = Self.query(
                "Boundary_Airspace", where: "LOCAL_TYPE='ARTCC_L' OR TYPE_CODE='FIR'", box: box, simplification: 0.02)
            found += try Self.decodeBoundaries(try await faa.get(url).body)
        }
        return found
    }

    public func airways(in region: BoundingBox) async throws -> [AirwaySegment] {
        var found: [AirwaySegment] = []
        for box in region.splitAtAntimeridian {
            let url = Self.query("ATS_Route", where: "1=1", box: box, simplification: 0.01, limit: 1000)
            found += try Self.decodeAirways(try await faa.get(url).body)
        }
        return found
    }

    public func imagery(_ kind: ImageryKind, in region: BoundingBox) async throws -> [ImageryCell] {
        var cells: [ImageryCell] = []
        for box in region.splitAtAntimeridian {
            let size = NOAAImagery.gridSize(for: kind, in: box)
            // Finer than the grid, so that small showers and lone strikes aren't lost between samples.
            let factor = kind == .lightning ? 4 : 2
            var grid = ImageryGrid(width: size.width, height: size.height)
            var failure: (any Error)?
            var answered = false
            let services = NOAAImagery.services(for: kind, in: box)
            for service in services {
                guard
                    let url = NOAAImagery.url(
                        service, box: box, width: size.width * factor, height: size.height * factor)
                else { continue }
                do {
                    guard
                        let read = ImageryGrid(image: try await imagery.get(url).body, kind: kind, factor: factor)
                    else { throw HTTPError.invalidResponse }
                    grid.combine(read)
                    answered = true
                } catch {
                    failure = error
                }
            }
            if !answered, let failure { throw failure }
            cells += grid.cells(kind: kind, in: box)
        }
        return cells
    }

    private static let weatherBase = URL(string: "https://aviationweather.gov/api/data")!
    private static let faaBase = URL(string: "https://services6.arcgis.com/ssFJjBXIUyZDrSYZ/arcgis/rest/services")!

    public func stations(in region: BoundingBox) async throws -> [StationWeather] {
        var found: [StationWeather] = []
        for box in region.splitAtAntimeridian {
            let bounds = Self.list([box.south, box.west, box.north, box.east])
            let url = Self.weatherBase.appending(path: "metar")
                .appending(queryItems: [.init(name: "bbox", value: bounds), .init(name: "format", value: "json")])
            found += try Self.decodeStations(try await weather.get(url).body)
        }
        return found
    }

    public func hazards(at date: Date) async throws -> [HazardArea] {
        // The US and the rest of the world are published separately.
        var found: [HazardArea] = []
        for product in ["airsigmet", "isigmet"] {
            let url = Self.weatherBase.appending(path: product)
                .appending(queryItems: [.init(name: "format", value: "json")])
            found += try Self.decodeHazards(try await weather.get(url).body)
        }
        return found.filter { $0.validUntil > date }
    }

    public func airspace(in region: BoundingBox) async throws -> [AirspaceArea] {
        var found: [AirspaceArea] = []
        for box in region.splitAtAntimeridian {
            let classes = try await faa.get(
                Self.query("Class_Airspace", where: "CLASS IN ('B','C','D')", box: box))
            let special = try await faa.get(Self.query("Special_Use_Airspace", where: "1=1", box: box))
            found += try Self.decodeAirspace(classes.body, prefix: "class")
            found += try Self.decodeAirspace(special.body, prefix: "sua")
        }
        return found
    }

    private static func list(_ values: [Double]) -> String {
        values.map { String(format: "%.3f", $0) }.joined(separator: ",")
    }

    static func query(
        _ service: String, where clause: String, box: BoundingBox, simplification: Double = 0.002, limit: Int = 500
    ) -> URL {
        faaBase.appending(path: "\(service)/FeatureServer/0/query")
            .appending(queryItems: [
                .init(name: "where", value: clause),
                .init(name: "geometry", value: list([box.west, box.south, box.east, box.north])),
                .init(name: "geometryType", value: "esriGeometryEnvelope"),
                .init(name: "inSR", value: "4326"),
                .init(name: "outSR", value: "4326"),
                .init(name: "spatialRel", value: "esriSpatialRelIntersects"),
                .init(name: "outFields", value: "*"),
                // Simplifies outlines, by default to about 200 m, which keeps responses small.
                .init(name: "maxAllowableOffset", value: String(simplification)),
                .init(name: "geometryPrecision", value: "4"),
                .init(name: "resultRecordCount", value: String(limit)),
                .init(name: "f", value: "geojson"),
            ])
    }

    // MARK: - Decoding

    /// Drops entries that don't decode instead of failing the whole response.
    private struct Lossy<Value: Decodable>: Decodable {
        var value: Value?
        init(from decoder: any Decoder) throws { value = try? Value(from: decoder) }
    }

    /// A field that arrives as a number or as text.
    private struct Loose: Decodable {
        var number: Double?
        var text: String

        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let value = try? c.decode(Double.self) {
                number = value
                text = value == value.rounded() ? String(Int(value)) : String(value)
            } else {
                text = try c.decode(String.self)
                number = Double(text)
            }
        }
    }

    private static func decodeList<Value: Decodable>(_ data: Data, of: Value.Type) throws -> [Value] {
        // No matching data answers 204 with no body.
        guard !data.isEmpty else { return [] }
        return try JSONDecoder().decode([Lossy<Value>].self, from: data).compactMap(\.value)
    }

    private struct Station: Decodable {
        var icaoId: String
        var name: String?
        var lat: Double
        var lon: Double
        var fltCat: String?
        var rawOb: String
        var wdir: Loose?
        var wspd: Loose?
        var temp: Loose?
    }

    static func decodeStations(_ data: Data) throws -> [StationWeather] {
        try decodeList(data, of: Station.self).map {
            StationWeather(
                id: $0.icaoId, name: $0.name ?? $0.icaoId,
                coordinate: Coordinate(latitude: $0.lat, longitude: $0.lon),
                category: $0.fltCat.flatMap(FlightCategory.init(rawValue:)), raw: $0.rawOb,
                windDirection: $0.wdir?.number,
                windSpeed: $0.wspd?.number.map { $0 * UnitConversion.metersPerSecondPerKnot },
                temperatureCelsius: $0.temp?.number)
        }
    }

    private struct Point: Decodable {
        var lat: Double
        var lon: Double
    }

    /// One ring, or several for a SIGMET covering more than one area.
    private enum Rings: Decodable {
        case rings([[Point]])

        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let one = try? c.decode([Point].self) {
                self = .rings([one])
            } else {
                self = .rings(try c.decode([[Point]].self))
            }
        }
    }

    private struct Sigmet: Decodable {
        var hazard: String?
        var validTimeTo: TimeInterval
        var base: Loose?
        var top: Loose?
        var altitudeLow1: Loose?
        var altitudeHi2: Loose?
        var rawSigmet: String?
        var rawAirSigmet: String?
        var coords: Rings
    }

    static func decodeHazards(_ data: Data) throws -> [HazardArea] {
        try decodeList(data, of: Sigmet.self).flatMap { sigmet -> [HazardArea] in
            guard case .rings(let rings) = sigmet.coords else { return [] }
            let raw = sigmet.rawSigmet ?? sigmet.rawAirSigmet ?? ""
            let feet = UnitConversion.metersPerFoot
            return rings.enumerated().compactMap { index, ring in
                // A line or a point can't be shaded.
                guard ring.count >= 3 else { return nil }
                return HazardArea(
                    id: "\(sigmet.validTimeTo) \(index) \(raw)",
                    hazard: sigmet.hazard ?? "SIGMET",
                    floor: (sigmet.base ?? sigmet.altitudeLow1)?.number.map { $0 * feet },
                    ceiling: (sigmet.top ?? sigmet.altitudeHi2)?.number.map { $0 * feet },
                    validUntil: Date(timeIntervalSince1970: sigmet.validTimeTo),
                    raw: raw,
                    polygon: ring.map { Coordinate(latitude: $0.lat, longitude: $0.lon) })
            }
        }
    }

    private struct Collection: Decodable {
        var features: [Lossy<Feature>]
    }

    private struct Feature: Decodable {
        var geometry: Geometry
        var properties: Properties
    }

    private struct Properties: Decodable {
        var OBJECTID: Int?
        var IDENT: String?
        var NAME: String?
        var CLASS: String?
        var TYPE_CODE: String?
        var LOWER_VAL: Loose?
        var LOWER_UOM: String?
        var LOWER_CODE: String?
        var UPPER_VAL: Loose?
        var UPPER_UOM: String?
        var UPPER_CODE: String?
    }

    /// GeoJSON polygons, keeping only outer rings.
    private struct Geometry: Decodable {
        var outlines: [[Coordinate]]

        private enum Keys: String, CodingKey { case type, coordinates }

        init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            let polygons: [[[[Double]]]]
            switch try c.decode(String.self, forKey: .type) {
            case "Polygon": polygons = [try c.decode([[[Double]]].self, forKey: .coordinates)]
            case "MultiPolygon": polygons = try c.decode([[[[Double]]]].self, forKey: .coordinates)
            default: polygons = []
            }
            outlines = polygons.compactMap { rings in
                rings.first?.compactMap { $0.count >= 2 ? Coordinate(latitude: $0[1], longitude: $0[0]) : nil }
            }
        }
    }

    static func decodeAirspace(_ data: Data, prefix: String) throws -> [AirspaceArea] {
        try JSONDecoder().decode(Collection.self, from: data).features.compactMap(\.value).enumerated()
            .flatMap { number, feature in
                let p = feature.properties
                return feature.geometry.outlines.enumerated().compactMap { index, outline -> AirspaceArea? in
                    guard outline.count >= 3 else { return nil }
                    return AirspaceArea(
                        id: "\(prefix) \(p.OBJECTID ?? number) \(index)",
                        name: p.NAME ?? "Airspace",
                        kind: kind(class: p.CLASS, type: p.TYPE_CODE),
                        floor: altitude(p.LOWER_VAL, unit: p.LOWER_UOM, reference: p.LOWER_CODE),
                        ceiling: altitude(p.UPPER_VAL, unit: p.UPPER_UOM, reference: p.UPPER_CODE),
                        polygon: outline)
                }
            }
    }

    static func decodeBoundaries(_ data: Data) throws -> [ControlBoundary] {
        try JSONDecoder().decode(Collection.self, from: data).features.compactMap(\.value).enumerated()
            .flatMap { number, feature in
                let p = feature.properties
                return feature.geometry.outlines.enumerated().compactMap { index, outline -> ControlBoundary? in
                    guard outline.count >= 3 else { return nil }
                    return ControlBoundary(
                        id: "boundary \(p.OBJECTID ?? number) \(index)",
                        code: p.IDENT ?? p.NAME ?? "ATC", name: p.NAME ?? p.IDENT ?? "Control area",
                        isFlightInformationRegion: p.TYPE_CODE == "FIR",
                        polygon: outline)
                }
            }
    }

    private struct Lines: Decodable {
        var features: [Lossy<Line>]
    }

    private struct Line: Decodable {
        struct Shape: Decodable {
            var type: String
            var coordinates: Paths
        }

        /// One path, or several for a multi-line.
        enum Paths: Decodable {
            case paths([[[Double]]])

            init(from decoder: any Decoder) throws {
                let c = try decoder.singleValueContainer()
                if let one = try? c.decode([[Double]].self) {
                    self = .paths([one])
                } else {
                    self = .paths(try c.decode([[[Double]]].self))
                }
            }
        }

        var geometry: Shape
        var properties: Properties
    }

    static func decodeAirways(_ data: Data) throws -> [AirwaySegment] {
        try JSONDecoder().decode(Lines.self, from: data).features.compactMap(\.value).enumerated()
            .flatMap { number, line -> [AirwaySegment] in
                guard let name = line.properties.IDENT, case .paths(let paths) = line.geometry.coordinates else {
                    return []
                }
                return paths.enumerated().compactMap { index, path in
                    let points = path.compactMap { $0.count >= 2 ? Coordinate(latitude: $0[1], longitude: $0[0]) : nil }
                    guard points.count >= 2 else { return nil }
                    return AirwaySegment(
                        id: "airway \(line.properties.OBJECTID ?? number) \(index)", name: name, points: points)
                }
            }
    }

    private static func kind(class airspaceClass: String?, type: String?) -> AirspaceArea.Kind {
        switch (airspaceClass, type) {
        case ("B", _): .classB
        case ("C", _): .classC
        case ("D", nil), ("D", "CLASS"): .classD
        case (_, "R"): .restricted
        case (_, "P"): .prohibited
        case (_, "W"): .warning
        case (_, "A"): .alert
        case (_, "MOA"): .military
        case ("D", _): .classD
        default: .other
        }
    }

    private static func altitude(_ value: Loose?, unit: String?, reference: String?) -> String {
        if reference == "SFC" && (value?.number ?? 0) == 0 { return "Surface" }
        // The FAA uses large negative values for "no stated limit".
        guard let value, (value.number ?? 0) > -1000 else { return "Not stated" }
        if unit == "FL" { return "FL\(value.text)" }
        let number = value.number.map { Int($0).formatted() } ?? value.text
        return [number, "ft", reference].compactMap { $0 }.joined(separator: " ")
    }
}

/// Fixed layers for demo mode and tests.
public struct MockMapLayers: MapLayerSource {
    private let center: Coordinate

    public init(center: Coordinate = Coordinate(latitude: 61.17, longitude: -149.99)) {
        self.center = center
    }

    private func square(north: Double, east: Double, size: Double) -> [Coordinate] {
        [(0.0, 0.0), (0, 1), (1, 1), (1, 0)].map {
            Coordinate(
                latitude: center.latitude + north + $0.0 * size,
                longitude: center.longitude + east + $0.1 * size * 2)
        }
    }

    public func boundaries(in region: BoundingBox) async throws -> [ControlBoundary] {
        [
            ControlBoundary(
                id: "demo-center", code: "ZPP", name: "Demo Center", isFlightInformationRegion: false,
                polygon: square(north: -1.4, east: -3.2, size: 2.8))
        ]
    }

    public func airways(in region: BoundingBox) async throws -> [AirwaySegment] {
        [
            AirwaySegment(
                id: "demo-v", name: "V000",
                points: square(north: -1, east: -2, size: 2).enumerated().filter { $0.offset % 2 == 0 }.map(\.element))
        ]
    }

    public func imagery(_ kind: ImageryKind, in region: BoundingBox) async throws -> [ImageryCell] {
        let north =
            switch kind {
            case .radar: 0.4
            case .clouds: -1.2
            case .lightning: -2.4
            }
        return (1...2).map { level in
            let inset = Double(level - 1) * 0.2
            return ImageryCell(
                kind: kind, level: level,
                bounds: BoundingBox(
                    south: center.latitude + north + inset, west: center.longitude + 0.6 + inset * 2,
                    north: center.latitude + north + 1 - inset, east: center.longitude + 2.6 - inset * 2))
        }
    }

    public func stations(in region: BoundingBox) async throws -> [StationWeather] {
        let categories: [FlightCategory] = [.vfr, .mvfr, .ifr, .lifr]
        return categories.enumerated().map { index, category in
            StationWeather(
                id: "PP\(index)A", name: "Demo station \(index + 1)",
                coordinate: Coordinate(
                    latitude: center.latitude - 0.8 + Double(index) * 0.45,
                    longitude: center.longitude - 1.6 + Double(index) * 0.9),
                category: category, raw: "PP\(index)A 041553Z 17006KT 10SM BKN027 02/00 A2929",
                windDirection: 170 + Double(index) * 40, windSpeed: 3, temperatureCelsius: 2)
        }.filter { region.contains($0.coordinate) }
    }

    public func hazards(at date: Date) async throws -> [HazardArea] {
        [
            HazardArea(
                id: "demo", hazard: "TURB", floor: 6096, ceiling: 10_668, validUntil: date.addingTimeInterval(3600),
                raw: "DEMO SIGMET SEV TURB FL200/350", polygon: square(north: 0.3, east: -2.2, size: 0.9))
        ]
    }

    public func airspace(in region: BoundingBox) async throws -> [AirspaceArea] {
        [
            AirspaceArea(
                id: "demo-c", name: "Demo Class C", kind: .classC, floor: "Surface", ceiling: "4,100 ft MSL",
                polygon: square(north: -0.2, east: -0.3, size: 0.4)),
            AirspaceArea(
                id: "demo-r", name: "Demo R-0000", kind: .restricted, floor: "Surface", ceiling: "11,000 ft MSL",
                polygon: square(north: -0.9, east: 0.5, size: 0.5)),
        ]
    }
}
