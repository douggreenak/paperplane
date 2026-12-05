import Foundation

/// Conversions between the SI units used internally and aviation units.
public enum UnitConversion {
    public static let metersPerFoot = 0.3048
    public static let metersPerNauticalMile = 1852.0
    public static let metersPerSecondPerKnot = 1852.0 / 3600.0
    public static let metersPerSecondPerFootPerMinute = 0.3048 / 60.0
}

/// How altitude, speed and vertical rate are shown to the user.
public enum UnitSystem: String, Codable, CaseIterable, Sendable {
    case aviation
    case metric
    case imperial

    public func altitude(meters: Double) -> String {
        switch self {
        case .aviation, .imperial: "\(whole(meters / UnitConversion.metersPerFoot)) ft"
        case .metric: "\(whole(meters)) m"
        }
    }

    public func distance(meters: Double) -> String {
        switch self {
        case .aviation: "\(whole(meters / UnitConversion.metersPerNauticalMile)) nm"
        case .metric: "\(whole(meters / 1000)) km"
        case .imperial: "\(whole(meters / 1609.344)) mi"
        }
    }

    public func speed(metersPerSecond v: Double) -> String {
        switch self {
        case .aviation: "\(whole(v / UnitConversion.metersPerSecondPerKnot)) kt"
        case .metric: "\(whole(v * 3.6)) km/h"
        case .imperial: "\(whole(v * 3600 / 1609.344)) mph"
        }
    }

    public func verticalRate(metersPerSecond v: Double) -> String {
        switch self {
        case .aviation, .imperial: "\(whole(v / UnitConversion.metersPerSecondPerFootPerMinute)) ft/min"
        case .metric: "\(v.formatted(.number.precision(.fractionLength(1)))) m/s"
        }
    }

    private func whole(_ value: Double) -> String {
        Int(value.rounded()).formatted()
    }
}
