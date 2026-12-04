import Foundation

/// Reads flights from an iCalendar file.
public enum ICSImporter {
    struct Event {
        var summary = ""
        var details = ""
        var location = ""
        var start: ImportCandidate.Moment?
        var end: ImportCandidate.Moment?
    }

    public static func candidates(from text: String, airports: AirportDatabase) -> [ImportCandidate] {
        events(in: text).compactMap { event in
            candidate(
                title: event.summary, location: event.location, notes: event.details, start: event.start,
                end: event.end, airports: airports)
        }
    }

    /// Shared with calendar import.
    public static func candidate(
        title: String, location: String, notes: String, start: ImportCandidate.Moment?, end: ImportCandidate.Moment?,
        airports: AirportDatabase
    ) -> ImportCandidate? {
        // The title is searched alone first: descriptions often mention other flights and codes.
        let everything = [title, location, notes].joined(separator: "\n")
        guard
            let found = FlightDetector.detect(in: title, airports: airports)
                ?? FlightDetector.detect(in: everything, airports: airports)
        else { return nil }
        return ImportCandidate(
            number: found.number, originCode: found.origin, destinationCode: found.destination, departure: start,
            arrival: end)
    }

    static func events(in text: String) -> [Event] {
        // Long lines are folded onto continuation lines that begin with a space or tab.
        let unfolded = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")
        var events: [Event] = []
        var current: Event?
        for line in unfolded.split(separator: "\n") {
            if line == "BEGIN:VEVENT" {
                current = Event()
            } else if line == "END:VEVENT" {
                if let current { events.append(current) }
                current = nil
            } else if current != nil, let colon = line.firstIndex(of: ":") {
                let head = line[..<colon].split(separator: ";")
                let value = String(line[line.index(after: colon)...])
                let zone = head.dropFirst().first { $0.hasPrefix("TZID=") }.map { String($0.dropFirst(5)) }
                switch head.first {
                case "SUMMARY": current?.summary = unescape(value)
                case "DESCRIPTION": current?.details = unescape(value)
                case "LOCATION": current?.location = unescape(value)
                case "DTSTART": current?.start = moment(value, zone: zone)
                case "DTEND": current?.end = moment(value, zone: zone)
                default: break
                }
            }
        }
        return events
    }

    /// `20261210T080000Z`, or a local time with or without a zone. All-day dates carry no time and give nil.
    static func moment(_ value: String, zone: String?) -> ImportCandidate.Moment? {
        guard let match = value.wholeMatch(of: /(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})(Z?)/) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = WallClock.utc
        let parts = DateComponents(
            year: Int(match.1), month: Int(match.2), day: Int(match.3), hour: Int(match.4), minute: Int(match.5),
            second: Int(match.6))
        guard let wall = calendar.date(from: parts) else { return nil }
        if match.7 == "Z" { return .instant(wall) }
        if let zone = zone.flatMap({ TimeZone(identifier: $0.trimmingCharacters(in: ["\""])) }) {
            return .instant(WallClock.instant(fromWall: wall, in: zone))
        }
        return .wall(wall)
    }

    private static func unescape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}
