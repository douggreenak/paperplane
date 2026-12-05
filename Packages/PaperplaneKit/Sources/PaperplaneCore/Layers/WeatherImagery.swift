import Foundation

#if canImport(ImageIO)
    import CoreGraphics
    import ImageIO
#endif

public enum ImageryKind: String, CaseIterable, Sendable {
    /// Precipitation seen by weather radar. United States and some territories only.
    case radar
    /// Cold cloud tops seen by satellites in infrared. Worldwide.
    case clouds
    /// Strikes in the last quarter hour. The Americas and the Pacific only.
    case lightning
}

/// A rectangle of one strength, read out of a weather picture. The map draws these as shapes because it can't lay a
/// picture over the ground.
public struct ImageryCell: Hashable, Sendable, Identifiable {
    public var kind: ImageryKind
    /// From 1, the weakest. Radar has four, lightning three, clouds two.
    public var level: Int
    public var bounds: BoundingBox

    public var id: String { "\(kind.rawValue) \(level) \(bounds.south) \(bounds.west) \(bounds.north) \(bounds.east)" }

    public init(kind: ImageryKind, level: Int, bounds: BoundingBox) {
        self.kind = kind
        self.level = level
        self.bounds = bounds
    }
}

/// Strengths over a grid of equal squares in Web Mercator, row zero at the north.
struct ImageryGrid: Equatable {
    var width: Int
    var height: Int
    var levels: [UInt8]

    init(width: Int, height: Int, levels: [UInt8]? = nil) {
        self.width = width
        self.height = height
        self.levels = levels ?? [UInt8](repeating: 0, count: width * height)
    }

    /// Strength shown by one pixel. Nothing for transparent ones.
    static func level(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8, kind: ImageryKind) -> UInt8 {
        guard alpha >= 128 else { return 0 }
        let (r, g, b) = (Int(red), Int(green), Int(blue))
        switch kind {
        case .radar:
            // The National Weather Service colour scale: greens are light rain, then yellow, orange, red, magenta.
            if r > 170 && g < 180 && b < 100 { return 4 }
            if r > 190 && g < 100 && b > 150 { return 4 }
            if r > 180 && g >= 180 && b < 100 { return 3 }
            if g > 110 && g > r + 40 && g > b + 40 { return 2 }
            return 1
        case .lightning:
            // Yellow through orange to dark red as strikes get denser.
            return g >= 170 ? 1 : g >= 80 ? 2 : 3
        case .clouds:
            // Infrared pictures are grey, brighter where colder.
            let brightness = (r + g + b) / 3
            return brightness >= 195 ? 2 : brightness >= 165 ? 1 : 0
        }
    }

    #if canImport(ImageIO)
        /// Reads an image, keeping the strongest of each `factor` by `factor` block of pixels.
        init?(image data: Data, kind: ImageryKind, factor: Int) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil),
                let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                image.width >= factor, image.height >= factor, image.width <= 2048, image.height <= 2048,
                let space = CGColorSpace(name: CGColorSpace.sRGB)
            else { return nil }
            let (w, h) = (image.width, image.height)
            var pixels = [UInt8](repeating: 0, count: w * h * 4)
            let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
                guard
                    let context = CGContext(
                        data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
                context.interpolationQuality = .none
                context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard drawn else { return nil }
            self.init(width: w / factor, height: h / factor)
            for y in 0..<height * factor {
                for x in 0..<width * factor {
                    let i = (y * w + x) * 4
                    let found = Self.level(
                        red: pixels[i], green: pixels[i + 1], blue: pixels[i + 2], alpha: pixels[i + 3], kind: kind)
                    let cell = (y / factor) * width + x / factor
                    levels[cell] = max(levels[cell], found)
                }
            }
        }
    #else
        /// Pictures can only be read on Apple platforms.
        init?(image data: Data, kind: ImageryKind, factor: Int) { nil }
    #endif

    /// Keeps the stronger of two readings of the same grid.
    mutating func combine(_ other: ImageryGrid) {
        guard other.width == width, other.height == height else { return }
        for i in levels.indices { levels[i] = max(levels[i], other.levels[i]) }
    }

    /// The fewest rectangles that a row by row sweep finds: neighbours along a row are joined, then equal runs in
    /// following rows.
    func cells(kind: ImageryKind, in box: BoundingBox) -> [ImageryCell] {
        struct Run: Hashable {
            var from: Int
            var to: Int
            var level: UInt8
        }
        var open: [Run: Int] = [:]
        var found: [ImageryCell] = []
        let (top, bottom) = (WebMercator.y(box.north), WebMercator.y(box.south))
        func close(_ run: Run, from row: Int, to end: Int) {
            func latitude(_ edge: Int) -> Double {
                WebMercator.latitude(top + (bottom - top) * Double(edge) / Double(height))
            }
            func longitude(_ edge: Int) -> Double { box.west + box.longitudeSpan * Double(edge) / Double(width) }
            found.append(
                ImageryCell(
                    kind: kind, level: Int(run.level),
                    bounds: BoundingBox(
                        south: latitude(end), west: longitude(run.from), north: latitude(row),
                        east: longitude(run.to))))
        }
        for row in 0...height {
            var runs: [Run] = []
            if row < height {
                var x = 0
                while x < width {
                    let level = levels[row * width + x]
                    var end = x + 1
                    while end < width && levels[row * width + end] == level { end += 1 }
                    if level > 0 { runs.append(Run(from: x, to: end, level: level)) }
                    x = end
                }
            }
            let current = Set(runs)
            for (run, started) in open where !current.contains(run) {
                close(run, from: started, to: row)
                open[run] = nil
            }
            for run in runs where open[run] == nil { open[run] = row }
        }
        return found.sorted { ($1.bounds.north, $0.bounds.west) < ($0.bounds.north, $1.bounds.west) }
    }
}

extension BoundingBox {
    /// Whether any weather radar picture reaches into this area.
    public var hasRadarCoverage: Bool { hasCoverage(.radar) }

    public func hasCoverage(_ kind: ImageryKind) -> Bool {
        splitAtAntimeridian.contains { !NOAAImagery.services(for: kind, in: $0).isEmpty }
    }
}

/// The projection weather pictures are requested in, matching a flat map.
enum WebMercator {
    static let radius = 6_378_137.0
    static let latitudeLimit = 85.0

    static func x(_ longitude: Double) -> Double { radius * longitude * .pi / 180 }

    static func y(_ latitude: Double) -> Double {
        let clamped = max(-latitudeLimit, min(latitudeLimit, latitude))
        return radius * log(tan(.pi / 4 + clamped * .pi / 360))
    }

    static func latitude(_ y: Double) -> Double { (2 * atan(exp(y / radius)) - .pi / 2) * 180 / .pi }
}

/// NOAA's public weather map services.
enum NOAAImagery {
    struct Service: Equatable {
        var address: String
        var layer: String
        var coverage: BoundingBox
    }

    static let radar: [Service] = [
        radarService("conus", BoundingBox(south: 20, west: -130, north: 55, east: -60)),
        radarService("alaska", BoundingBox(south: 50, west: -180, north: 75, east: -126)),
        radarService("hawaii", BoundingBox(south: 15, west: -164, north: 26, east: -150)),
        radarService("carib", BoundingBox(south: 10, west: -90, north: 25, east: -60)),
        radarService("guam", BoundingBox(south: 9, west: 138, north: 18, east: 152)),
    ]

    static let clouds = Service(
        address: "https://nowcoast.noaa.gov/geoserver/satellite/wms",
        layer: "global_longwave_imagery_mosaic", coverage: .world)

    private static func radarService(_ area: String, _ coverage: BoundingBox) -> Service {
        Service(
            address: "https://opengeo.ncep.noaa.gov/geoserver/\(area)/\(area)_bref_qcd/ows",
            layer: "\(area)_bref_qcd", coverage: coverage)
    }

    /// Covers 25° south to 80° north, from 110° east across the date line to Greenwich.
    static let lightning = Service(
        address: "https://nowcoast.noaa.gov/geoserver/lightning_detection/wms",
        layer: "ldn_lightning_strike_density", coverage: BoundingBox(south: -25, west: 110, north: 80, east: 0))

    static func services(for kind: ImageryKind, in box: BoundingBox) -> [Service] {
        let all =
            switch kind {
            case .radar: radar
            case .clouds: [clouds]
            case .lightning: [lightning]
            }
        return all.filter { $0.coverage.intersects(box) }
    }

    /// Squares along the longer side of the grid. Clouds cover far more of the map, so theirs are coarser.
    static func gridSize(for kind: ImageryKind, in box: BoundingBox) -> (width: Int, height: Int) {
        let longest = kind == .clouds ? 64.0 : 96.0
        let across = WebMercator.x(box.longitudeSpan)
        let down = WebMercator.y(box.north) - WebMercator.y(box.south)
        let scale = longest / max(across, down, 1)
        return (max(1, Int((across * scale).rounded())), max(1, Int((down * scale).rounded())))
    }

    /// The box must not cross the antimeridian.
    static func url(_ service: Service, box: BoundingBox, width: Int, height: Int) -> URL? {
        let bounds = [
            WebMercator.x(box.west), WebMercator.y(box.south), WebMercator.x(box.east), WebMercator.y(box.north),
        ]
        .map { String(format: "%.0f", $0) }.joined(separator: ",")
        return URL(string: service.address)?.appending(queryItems: [
            .init(name: "SERVICE", value: "WMS"),
            .init(name: "VERSION", value: "1.1.1"),
            .init(name: "REQUEST", value: "GetMap"),
            .init(name: "LAYERS", value: service.layer),
            .init(name: "STYLES", value: ""),
            .init(name: "SRS", value: "EPSG:3857"),
            .init(name: "BBOX", value: bounds),
            .init(name: "WIDTH", value: String(width)),
            .init(name: "HEIGHT", value: String(height)),
            .init(name: "FORMAT", value: "image/png"),
            .init(name: "TRANSPARENT", value: "TRUE"),
        ])
    }
}
