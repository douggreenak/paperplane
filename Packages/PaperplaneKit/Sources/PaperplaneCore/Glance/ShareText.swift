import Foundation

extension Flight {
    /// A plain-text summary to send to someone. Times are on each airport's own clocks.
    public var shareText: String {
        var lines = ["\(number): \(origin.airport.code) → \(destination.airport.code)"]
        if status == .cancelled { lines.append("Cancelled") }
        if let departureTime { lines.append(Self.line("Departs", departureTime, origin)) }
        if let arrivalTime { lines.append(Self.line("Arrives", arrivalTime, destination)) }
        if let baggageClaim { lines.append("Baggage claim \(baggageClaim)") }
        return lines.joined(separator: "\n")
    }

    private static func line(_ verb: String, _ date: Date, _ end: FlightEndpoint) -> String {
        var style = Date.FormatStyle.dateTime.weekday().month().day().hour().minute().timeZone()
        style.timeZone = end.airport.timeZone ?? .current
        let place = [end.terminal.map { "terminal \($0)" }, end.gate.map { "gate \($0)" }].compactMap(\.self)
        return "\(verb) \(date.formatted(style))" + (place.isEmpty ? "" : ", " + place.joined(separator: ", "))
    }
}
