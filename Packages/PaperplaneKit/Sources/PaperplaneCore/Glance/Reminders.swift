import Foundation

public struct ReminderPreferences: Codable, Hashable, Sendable {
    public var isEnabled = false
    public var dayBefore = true
    public var boarding = true
    public var departure = false
    public var arrival = true
    public var hasQuietHours = true
    /// Hours of the day, 0 to 23, on this device's clock.
    public var quietStart = 22
    public var quietEnd = 7

    public init() {}

    public init(json: String) {
        self = (try? JSONDecoder().decode(ReminderPreferences.self, from: Data(json.utf8))) ?? ReminderPreferences()
    }

    public var json: String {
        (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    /// Handles ranges that wrap past midnight.
    public func isQuiet(hour: Int) -> Bool {
        guard hasQuietHours, quietStart != quietEnd else { return false }
        return quietStart < quietEnd ? (quietStart..<quietEnd).contains(hour) : hour >= quietStart || hour < quietEnd
    }
}

public struct Reminder: Hashable, Sendable, Identifiable {
    public var id: String
    public var date: Date
    public var title: String
    public var body: String
    /// Delivered without sound.
    public var isSilent: Bool
}

/// Reminders from the times the user entered. They don't know about real delays.
public enum ReminderPlanner {
    /// iOS keeps at most 64 pending notifications per app.
    public static let limit = 60

    public static func plan(
        _ flights: [GlanceFlight], preferences: ReminderPreferences, muted: Set<UUID> = [], now: Date,
        calendar: Calendar = .current
    ) -> [Reminder] {
        guard preferences.isEnabled else { return [] }
        let reminders = flights.filter { !$0.isCancelled && !muted.contains($0.id) }.flatMap { flight in
            var list: [(String, Date, String, String)] = []
            let gate = flight.gate.map { " Gate \($0)." } ?? ""
            if preferences.dayBefore {
                list.append(
                    (
                        "day", flight.departure.addingTimeInterval(-86_400), "\(flight.number) is tomorrow",
                        "\(flight.route) departs at \(flight.departureText)."
                    ))
            }
            if preferences.boarding {
                list.append(
                    (
                        "boarding", flight.departure.addingTimeInterval(-Flight.boardingLead),
                        "\(flight.number) should be boarding soon", "Departure \(flight.departureText).\(gate)"
                    ))
            }
            if preferences.departure {
                list.append(
                    ("departure", flight.departure, "\(flight.number) departure time", "\(flight.route).\(gate)"))
            }
            if preferences.arrival {
                list.append(
                    (
                        "arrival", flight.arrival, "\(flight.number) arrival time",
                        "Scheduled into \(flight.destination) at \(flight.arrivalText)."
                    ))
            }
            return list.filter { $0.1 > now }.map { kind, date, title, body in
                Reminder(
                    id: "\(flight.id.uuidString).\(kind)", date: date, title: title, body: body,
                    isSilent: preferences.isQuiet(hour: calendar.component(.hour, from: date)))
            }
        }
        return Array(reminders.sorted { $0.date < $1.date }.prefix(limit))
    }
}
