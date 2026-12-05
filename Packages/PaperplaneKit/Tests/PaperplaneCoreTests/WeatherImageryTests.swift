import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import PaperplaneCore

/// A picture with the given pixels, as the weather services send them.
private func png(width: Int, height: Int, _ color: (Int, Int) -> (UInt8, UInt8, UInt8, UInt8)) throws -> Data {
    var pixels: [UInt8] = []
    for y in 0..<height {
        for x in 0..<width {
            let c = color(x, y)
            pixels += [c.0, c.1, c.2, c.3]
        }
    }
    let provider = try #require(CGDataProvider(data: Data(pixels) as CFData))
    let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
    let made = CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider,
        decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    let image = try #require(made)
    let data = NSMutableData()
    let writer = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
    let destination = try #require(writer)
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

@Test func radarColoursBecomeStrengths() {
    func level(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) -> UInt8 {
        ImageryGrid.level(red: r, green: g, blue: b, alpha: a, kind: .radar)
    }
    #expect(level(0, 200, 0, 0) == 0)
    #expect(level(90, 110, 170) == 1)
    #expect(level(0, 200, 0) == 2)
    #expect(level(250, 240, 0) == 3)
    #expect(level(250, 140, 0) == 4)
    #expect(level(230, 0, 0) == 4)
    #expect(level(250, 0, 250) == 4)
}

@Test func imagesAreReadNorthFirstKeepingTheStrongestPixel() throws {
    // One green pixel in the top left block, one red one in the bottom right.
    let data = try png(width: 4, height: 4) { x, y in
        if (x, y) == (1, 0) { return (0, 200, 0, 255) }
        if (x, y) == (3, 3) { return (230, 0, 0, 255) }
        return (0, 0, 0, 0)
    }
    let grid = try #require(ImageryGrid(image: data, kind: .radar, factor: 2))
    #expect(grid == ImageryGrid(width: 2, height: 2, levels: [2, 0, 0, 4]))
    #expect(ImageryGrid(image: Data("not an image".utf8), kind: .radar, factor: 2) == nil)
}

@Test func equalSquaresAreJoinedIntoRectangles() {
    let grid = ImageryGrid(
        width: 4, height: 3,
        levels: [
            1, 1, 0, 2,
            1, 1, 0, 2,
            0, 0, 0, 2,
        ])
    let box = BoundingBox(south: 0, west: 10, north: 30, east: 50)
    let cells = grid.cells(kind: .radar, in: box)
    #expect(cells.count == 2)
    let first = cells.first { $0.level == 1 }
    #expect(first?.bounds.west == 10)
    #expect(first?.bounds.east == 30)
    #expect(abs((first?.bounds.north ?? 0) - 30) < 1e-9)
    let second = cells.first { $0.level == 2 }
    #expect(second?.bounds.west == 40)
    #expect(abs(second?.bounds.south ?? 1) < 1e-9)
}

@Test func rowsFollowTheMapProjection() {
    let grid = ImageryGrid(width: 1, height: 2, levels: [1, 0])
    let north = grid.cells(kind: .clouds, in: BoundingBox(south: 0, west: 0, north: 80, east: 10))[0]
    // Half way down a flat map is well north of half way in degrees.
    #expect(north.bounds.south > 55 && north.bounds.south < 60)
}

@Test func radarIsAskedOnlyWhereItReaches() {
    let anchorage = BoundingBox(south: 59, west: -154, north: 63, east: -146)
    let london = BoundingBox(south: 50, west: -2, north: 53, east: 2)
    #expect(anchorage.hasRadarCoverage)
    #expect(!london.hasRadarCoverage)
    #expect(NOAAImagery.services(for: .radar, in: anchorage).map(\.layer) == ["alaska_bref_qcd"])
    #expect(NOAAImagery.services(for: .clouds, in: london) == [NOAAImagery.clouds])
    let size = NOAAImagery.gridSize(for: .radar, in: anchorage)
    #expect(max(size.width, size.height) == 96)
    let url = NOAAImagery.url(NOAAImagery.clouds, box: london, width: 10, height: 12)?.absoluteString ?? ""
    #expect(url.contains("SRS=EPSG:3857") && url.contains("WIDTH=10") && url.contains("HEIGHT=12"))
}

@Test func controlBoundariesAndAirwaysDecode() throws {
    let boundaries = try PublicMapLayers.decodeBoundaries(
        Data(
            """
            {"features":[{"geometry":{"type":"Polygon","coordinates":[[[-150,60],[-149,60],[-149,61],[-150,60]]]},
            "properties":{"OBJECTID":7,"IDENT":"ZAN","NAME":"ANCHORAGE CONTINENTAL FIR","TYPE_CODE":"FIR"}}]}
            """.utf8))
    #expect(boundaries.map(\.code) == ["ZAN"])
    #expect(boundaries.first?.isFlightInformationRegion == true)
    let airways = try PublicMapLayers.decodeAirways(
        Data(
            """
            {"features":[{"geometry":{"type":"LineString","coordinates":[[-152,61.28],[-156,61.25]]},
            "properties":{"OBJECTID":40,"IDENT":"R220"}},
            {"geometry":{"type":"MultiLineString","coordinates":[[[-1,1],[-2,2]],[[-3,3]]]},
            "properties":{"OBJECTID":41,"IDENT":"V1"}},
            {"geometry":{"type":"LineString","coordinates":[[-1,1],[-2,2]]},"properties":{"OBJECTID":42}}]}
            """.utf8))
    #expect(airways.map(\.name) == ["R220", "V1"])
    #expect(airways.first?.points.first == Coordinate(latitude: 61.28, longitude: -152))
}

@Test func lightningColoursAndCoverage() {
    func level(_ g: UInt8) -> UInt8 { ImageryGrid.level(red: 230, green: g, blue: 0, alpha: 255, kind: .lightning) }
    #expect([level(230), level(130), level(20)] == [1, 2, 3])
    #expect(BoundingBox(south: 59, west: -154, north: 63, east: -146).hasCoverage(.lightning))
    #expect(!BoundingBox(south: 50, west: 5, north: 53, east: 15).hasCoverage(.lightning))
}
