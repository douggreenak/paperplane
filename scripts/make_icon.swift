// Draws the app icon and writes the asset catalogs. Run from the repository root: swift scripts/make_icon.swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        colorSpace: space,
        components: [CGFloat(hex >> 16 & 255) / 255, CGFloat(hex >> 8 & 255) / 255, CGFloat(hex & 255) / 255, alpha])!
}

/// The artwork on a 1024 point square, y pointing down.
func artwork(_ context: CGContext) {
    let sky = CGGradient(
        colorsSpace: space, colors: [color(0x151B45), color(0x6A3F7C), color(0xF08A5D)] as CFArray,
        locations: [0, 0.56, 1])!
    context.drawLinearGradient(
        sky, start: CGPoint(x: 200, y: 0), end: CGPoint(x: 824, y: 1024),
        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

    // The flight path behind the plane.
    context.saveGState()
    context.setStrokeColor(color(0xFFFFFF, 0.7))
    context.setLineWidth(22)
    context.setLineCap(.round)
    context.setLineDash(phase: 0, lengths: [2, 58])
    context.move(to: CGPoint(x: 150, y: 868))
    context.addCurve(to: CGPoint(x: 438, y: 640), control1: CGPoint(x: 330, y: 900), control2: CGPoint(x: 455, y: 790))
    context.strokePath()
    context.restoreGState()

    // A folded paper dart: two wings and the keel under the crease.
    let nose = CGPoint(x: 868, y: 196)
    let leftTip = CGPoint(x: 150, y: 442)
    let fold = CGPoint(x: 448, y: 574)
    let rightTip = CGPoint(x: 612, y: 842)
    let keel = CGPoint(x: 466, y: 726)

    func face(_ points: [CGPoint], _ fill: UInt32) {
        context.addLines(between: points)
        context.closePath()
        context.setFillColor(color(fill))
        context.fillPath()
    }

    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -26), blur: 60, color: color(0x150A26, 0.45))
    context.beginTransparencyLayer(auxiliaryInfo: nil)
    face([nose, leftTip, fold], 0xFFFFFF)
    face([nose, fold, keel], 0xB9A9CF)
    face([nose, fold, rightTip], 0xEDE3F1)
    context.endTransparencyLayer()
    context.restoreGState()
}

/// `inset` gives the Mac shape: a rounded tile with clear space around it. Zero fills the square.
func render(pixels: Int, mac: Bool) -> CGImage {
    let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: (mac ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)!
    context.interpolationQuality = .high
    context.translateBy(x: 0, y: CGFloat(pixels))
    context.scaleBy(x: CGFloat(pixels) / 1024, y: -CGFloat(pixels) / 1024)
    if mac {
        let tile = CGPath(
            roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186,
            transform: nil)
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -10 * CGFloat(pixels) / 1024), blur: 24 * CGFloat(pixels) / 1024,
            color: color(0x000000, 0.3))
        context.addPath(tile)
        context.setFillColor(color(0x6A3F7C))
        context.fillPath()
        context.restoreGState()
        context.addPath(tile)
        context.clip()
        context.translateBy(x: 100, y: 100)
        context.scaleBy(x: 824.0 / 1024, y: 824.0 / 1024)
    }
    artwork(context)
    return context.makeImage()!
}

func write(_ image: CGImage, to url: URL) {
    let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, image, nil)
    precondition(CGImageDestinationFinalize(destination), "Couldn't write \(url.path)")
}

func catalog(_ folder: String, _ images: [(name: String, pixels: Int, mac: Bool, entry: [String: String])]) throws {
    let root = URL(fileURLWithPath: folder)
    let set = root.appendingPathComponent("AppIcon.appiconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    let info: [String: Any] = ["author": "xcode", "version": 1]
    func json(_ value: [String: Any], to url: URL) throws {
        try JSONSerialization.data(withJSONObject: value, options: [.prettyPrinted, .sortedKeys]).write(to: url)
    }
    try json(["info": info], to: root.appendingPathComponent("Contents.json"))
    var entries: [[String: String]] = []
    for image in images {
        write(render(pixels: image.pixels, mac: image.mac), to: set.appendingPathComponent(image.name))
        entries.append(image.entry.merging(["filename": image.name]) { first, _ in first })
    }
    try json(["images": entries, "info": info], to: set.appendingPathComponent("Contents.json"))
}

var app = [
    (name: "ios.png", pixels: 1024, mac: false, entry: ["idiom": "universal", "platform": "ios", "size": "1024x1024"])
]
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        app.append(
            (
                name: "mac-\(size)@\(scale)x.png", pixels: size * scale, mac: true,
                entry: ["idiom": "mac", "size": "\(size)x\(size)", "scale": "\(scale)x"]
            ))
    }
}
try catalog("App/Assets.xcassets", app)
try catalog(
    "Watch/Assets.xcassets",
    [
        (
            name: "watch.png", pixels: 1024, mac: false,
            entry: ["idiom": "universal", "platform": "watchos", "size": "1024x1024"]
        )
    ])
