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

extension GlanceFlight {
    private static func dayAndTime(_ date: Date, zone: String?) -> String {
        var style = Date.FormatStyle.dateTime.weekday().month().day().hour().minute()
        style.timeZone = zone.flatMap(TimeZone.init(identifier:)) ?? .current
        return date.formatted(style)
    }

    /// The first line of a flight sent in Messages, such as `AS134 ANC → SEA`.
    public var messageCaption: String { "\(number) \(route)" }

    /// The times, each on the clock of its own airport.
    public var messageSubcaption: String {
        "Departs \(Self.dayAndTime(departure, zone: originZone)). Arrives \(Self.dayAndTime(arrival, zone: destinationZone))."
    }

    /// Where the flight stands by its times, which no airline has confirmed.
    public func messageStatus(at now: Date) -> String {
        [phase(at: now), delayText, gate.map { "gate \($0)" }].compactMap(\.self).joined(separator: ", ")
    }

    /// Plain text for the message's summary and for anything that can't show the card.
    public func messageText(at now: Date) -> String {
        "\(messageCaption). \(messageStatus(at: now)). \(messageSubcaption)"
    }
}
