import Foundation

public enum CSV {
    /// RFC 4180 rows. Handles quoted fields containing commas, quotes and newlines.
    public static func parse(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var quoted = false
        // Normalise line endings first: "\r\n" is a single Character in Swift.
        var iterator = text.replacingOccurrences(of: "\r\n", with: "\n").makeIterator()
        var pending: Character?
        while let c = pending ?? iterator.next() {
            pending = nil
            if quoted {
                if c == "\"" {
                    let next = iterator.next()
                    if next == "\"" {
                        field.append("\"")
                    } else {
                        quoted = false
                        pending = next
                    }
                } else {
                    field.append(c)
                }
            } else if c == "\"" && field.isEmpty {
                quoted = true
            } else if c == "," {
                row.append(field)
                field = ""
            } else if c == "\n" || c == "\r" {
                row.append(field)
                field = ""
                rows.append(row)
                row = []
            } else {
                field.append(c)
            }
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.filter { $0 != [""] }
    }

    public static func line(_ fields: [String]) -> String {
        fields.map { field in
            field.contains(where: { $0 == "," || $0 == "\"" || $0.isNewline })
                ? "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : field
        }.joined(separator: ",")
    }
}

/// Reads flight logs with a header row: Paperplane's own export, and logs with date, number and airport columns
/// such as MyFlightradar24's.
public enum CSVImporter {
    public static func candidates(from text: String) -> [ImportCandidate] {
        var rows = CSV.parse(text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text)
        guard !rows.isEmpty else { return [] }
        let header = rows.removeFirst().map { $0.lowercased().trimmingCharacters(in: .whitespaces) }
        func column(_ names: String...) -> Int? { names.lazy.compactMap { header.firstIndex(of: $0) }.first }
        guard let number = column("flight number", "flight", "flight_number"),
            let from = column("from", "origin", "departure airport"),
            let to = column("to", "destination", "arrival airport")
        else { return [] }
        let departure = column("departure")
        let arrival = column("arrival")
        let date = column("date")
        let departureTime = column("dep time", "departure time")
        let arrivalTime = column("arr time", "arrival time")
        let registration = column("registration", "tail number")
        let notes = column("notes", "note")

        return rows.compactMap { row in
            func value(_ index: Int?) -> String {
                index.flatMap { $0 < row.count ? row[$0].trimmingCharacters(in: .whitespaces) : nil } ?? ""
            }
            guard let origin = code(value(from)), let destination = code(value(to)), !value(number).isEmpty else {
                return nil
            }
            var candidate = ImportCandidate(
                number: value(number).uppercased().filter { !$0.isWhitespace }, originCode: origin,
                destinationCode: destination, registration: value(registration).isEmpty ? nil : value(registration),
                notes: unguard(value(notes)))
            if let leaves = try? Date(value(departure), strategy: .iso8601) {
                candidate.departure = .instant(leaves)
                candidate.arrival = (try? Date(value(arrival), strategy: .iso8601)).map { .instant($0) }
            } else if let day = day(value(date)) {
                candidate.day = day
                let leaves = seconds(value(departureTime)).map { day.addingTimeInterval($0) }
                candidate.departure = leaves.map { .wall($0) }
                if let leaves, var lands = seconds(value(arrivalTime)).map({ day.addingTimeInterval($0) }) {
                    // Only the departure date is given. Overnight flights land "earlier" on the clock.
                    if lands < leaves.addingTimeInterval(-3 * 3600) { lands.addTimeInterval(86_400) }
                    candidate.arrival = .wall(lands)
                }
            } else {
                return nil
            }
            return candidate
        }
    }

    /// `ANC`, `PANC`, or text ending like `Anchorage / Ted Stevens (ANC/PANC)`.
    static func code(_ value: String) -> String? {
        if let match = value.firstMatch(of: /\(([A-Z]{3})(?:\/[A-Z]{4})?\)/) { return String(match.1) }
        let upper = value.uppercased()
        return upper.wholeMatch(of: /[A-Z]{3,4}/) != nil ? upper : nil
    }

    /// `2026-12-10`, as a wall time at midnight.
    private static func day(_ value: String) -> Date? {
        guard let match = value.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = WallClock.utc
        return calendar.date(from: DateComponents(year: Int(match.1), month: Int(match.2), day: Int(match.3)))
    }

    private static func seconds(_ value: String) -> TimeInterval? {
        guard let match = value.wholeMatch(of: /(\d{1,2}):(\d{2})(?::\d{2})?/), let hour = Int(match.1),
            let minute = Int(match.2), hour < 24, minute < 60
        else { return nil }
        return TimeInterval(hour * 3600 + minute * 60)
    }

    /// Removes the apostrophe the exporter adds in front of formula-like text.
    private static func unguard(_ value: String) -> String {
        value.count > 1 && value.hasPrefix("'") && "=+-@".contains(value.dropFirst().first!)
            ? String(value.dropFirst()) : value
    }
}
