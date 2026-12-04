import Foundation

public struct ExportItem: Sendable {
    public var flight: Flight
    public var notes: String

    public init(flight: Flight, notes: String = "") {
        self.flight = flight
        self.notes = notes
    }
}

public enum Exporter {
    public static func csv(_ items: [ExportItem]) -> String {
        let header = [
            "Flight number", "From", "To", "Departure", "Arrival", "Airline", "Registration", "Status", "Notes",
        ]
        let rows = items.map { item in
            let f = item.flight
            return [
                f.number, f.origin.airport.code, f.destination.airport.code,
                f.departureTime?.formatted(.iso8601) ?? "", f.arrivalTime?.formatted(.iso8601) ?? "",
                f.airline?.name ?? "", f.registration ?? "", f.status == .cancelled ? "cancelled" : "",
                spreadsheetSafe(item.notes),
            ]
        }
        return ([header] + rows).map(CSV.line).joined(separator: "\r\n") + "\r\n"
    }

    /// Stops spreadsheets treating free text as a formula.
    private static func spreadsheetSafe(_ text: String) -> String {
        text.first.map { "=+-@".contains($0) } == true ? "'" + text : text
    }

    public static func iCalendar(_ items: [ExportItem], now: Date = .now) -> String {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Paperplane//EN"]
        for item in items {
            let f = item.flight
            guard let start = f.departureTime, let end = f.arrivalTime else { continue }
            lines += [
                "BEGIN:VEVENT",
                "UID:\(f.id.uuidString)@paperplane",
                "DTSTAMP:\(stamp(now))",
                "DTSTART:\(stamp(start))",
                "DTEND:\(stamp(end))",
                "SUMMARY:" + escape("\(f.number) \(f.origin.airport.code)-\(f.destination.airport.code)"),
                "LOCATION:" + escape("\(f.origin.airport.name) (\(f.origin.airport.code))"),
            ]
            if !item.notes.isEmpty { lines.append("DESCRIPTION:" + escape(item.notes)) }
            if f.status == .cancelled { lines.append("STATUS:CANCELLED") }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return lines.map(fold).joined(separator: "\r\n") + "\r\n"
    }

    private static func stamp(_ date: Date) -> String {
        date.formatted(.iso8601.dateSeparator(.omitted).timeSeparator(.omitted))
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,").replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    /// Lines longer than 75 bytes continue on lines starting with a space.
    private static func fold(_ line: String) -> String {
        var result = ""
        var length = 0
        for character in line {
            let size = String(character).utf8.count
            if length + size > 73 {
                result += "\r\n "
                length = 1
            }
            result.append(character)
            length += size
        }
        return result
    }

    public static func kml(_ items: [ExportItem]) -> String {
        let placemarks = items.map { item in
            let f = item.flight
            let points = f.origin.airport.coordinate.greatCircle(to: f.destination.airport.coordinate)
                .map { "\($0.longitude),\($0.latitude)" }
                .joined(separator: " ")
            let name = xml("\(f.number) \(f.origin.airport.code)-\(f.destination.airport.code)")
            return """
                <Placemark><name>\(name)</name><LineString><tessellate>1</tessellate><coordinates>\(points)</coordinates></LineString></Placemark>
                """
        }
        return """
            <?xml version="1.0" encoding="UTF-8"?>
            <kml xmlns="http://www.opengis.net/kml/2.2"><Document><name>Paperplane flights</name>
            \(placemarks.joined(separator: "\n"))
            </Document></kml>

            """
    }

    private static func xml(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
