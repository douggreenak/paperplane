import Foundation
import PaperplaneCore

enum FlightFormat {
    /// A time on the airport's own clocks, such as "8:00 AM AKST".
    static func time(_ date: Date, at airport: Airport) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute().timeZone()
        style.timeZone = airport.timeZone ?? .current
        return date.formatted(style)
    }

    static func day(_ date: Date, at airport: Airport) -> String {
        var style = Date.FormatStyle.dateTime.weekday().month().day()
        style.timeZone = airport.timeZone ?? .current
        return date.formatted(style)
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        return minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m"
    }

    static func distance(_ meters: Double, units: UnitSystem) -> String {
        units.distance(meters: meters)
    }
}
