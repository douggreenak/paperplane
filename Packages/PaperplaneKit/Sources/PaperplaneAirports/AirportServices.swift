import Foundation
import PaperplaneCore

/// What the airport screens need from outside.
public struct AirportServices: Sendable {
    public var info: any AirportInfoSource
    public var traffic: any FlightDataProvider
    public var airports: AirportDatabase
    public var runways: RunwayDatabase
    public var layout: any AirportLayoutSource

    public init(
        info: any AirportInfoSource,
        traffic: any FlightDataProvider,
        airports: AirportDatabase = .bundled,
        runways: RunwayDatabase = .bundled,
        layout: any AirportLayoutSource = OSMAirportLayout.shared
    ) {
        self.info = info
        self.traffic = traffic
        self.airports = airports
        self.runways = runways
        self.layout = layout
    }
}

/// Airport codes the user has starred, kept as a comma separated string in user defaults.
public struct SavedAirports {
    public static let key = "savedAirports"

    var storage: String

    public init(storage: String) {
        self.storage = storage
    }

    public var codes: [String] { storage.split(separator: ",").map(String.init) }

    func contains(_ code: String) -> Bool { codes.contains(code) }

    func toggling(_ code: String) -> String {
        (contains(code) ? codes.filter { $0 != code } : codes + [code]).joined(separator: ",")
    }
}

enum WeatherFormat {
    static func temperature(_ celsius: Double, units: UnitSystem) -> String {
        units == .imperial ? "\(Int((celsius * 9 / 5 + 32).rounded()))°F" : "\(Int(celsius.rounded()))°C"
    }

    static func wind(_ wind: Wind, units: UnitSystem) -> String {
        if wind.speed < 0.5 { return "Calm" }
        let direction = wind.direction.map { String(format: "%03d°", $0) } ?? "Variable"
        let gust = wind.gust.map { ", gusting \(units.speed(metersPerSecond: $0))" } ?? ""
        return "\(direction) at \(units.speed(metersPerSecond: wind.speed))\(gust)"
    }

    static func pressure(_ hectopascals: Double, units: UnitSystem) -> String {
        units == .metric
            ? "\(Int(hectopascals.rounded())) hPa"
            : String(format: "%.2f inHg", hectopascals * 0.0295299830714)
    }

    static func clouds(_ layers: [CloudLayer], units: UnitSystem) -> String {
        guard !layers.isEmpty else { return "None reported" }
        return layers.map { layer in
            [layer.cover, layer.base.map { units.altitude(meters: $0) }].compactMap { $0 }.joined(separator: " ")
        }.joined(separator: ", ")
    }
}
