import PaperplaneCore
import SwiftUI

private func percent(_ share: Double) -> String {
    share.formatted(.percent.precision(.fractionLength(share < 0.1 ? 1 : 0)))
}

private func monthName(_ text: String) -> String {
    let parts = text.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 2,
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: parts[0], month: parts[1]))
    else { return text }
    return date.formatted(.dateTime.month(.abbreviated).year())
}

/// Where the counts come from and what they leave out.
private struct OnTimeFooter: View {
    let database: OnTimeDatabase

    var body: some View {
        let span = database.period.map { "\(monthName($0.first)) to \(monthName($0.last))" } ?? "a recent year"
        Text(
            "US Department of Transportation, \(span), flights of US airlines inside, into and out of the United States. "
                + "Late means 15 or more minutes after schedule. How it went before says little about one day."
        )
    }
}

/// The rows that describe a record.
struct OnTimeRows: View {
    let record: OnTimeRecord

    var body: some View {
        if let share = record.onTimeShare {
            LabeledContent("Arrived on time", value: percent(share))
        }
        if let minutes = record.averageLateMinutes {
            LabeledContent("When late, by", value: "\(minutes) min on average")
        }
        if let share = record.cancelledShare {
            LabeledContent("Cancelled", value: percent(share))
        }
        LabeledContent("Flights counted", value: record.scheduled.formatted())
    }
}

/// How this flight, or its airline on its route, has gone, with the other airlines on the route.
public struct FlightOnTimeSection: View {
    private let flight: Flight
    private let database: OnTimeDatabase

    public init(flight: Flight, database: OnTimeDatabase = .bundled) {
        self.flight = flight
        self.database = database
    }

    public var body: some View {
        let term = SearchTerm(flight.number).iataFlight
        let carrier = flight.airline?.iata ?? term?.airline
        let number = term.flatMap { Int($0.number) }
        if let origin = flight.origin.airport.iata, let destination = flight.destination.airport.iata,
            let carrier
        {
            let own = number.flatMap {
                database.flight(carrier: carrier, number: $0, origin: origin, destination: destination)
            }
            let route = database.route(carrier: carrier, origin: origin, destination: destination)
            if let record = own?.onTimeShare != nil ? own : route {
                let others = database.airlines(origin: origin, destination: destination).filter {
                    $0.carrier != carrier
                }
                Section {
                    OnTimeRows(record: record)
                    if others.count > 0 {
                        DisclosureGroup("Other airlines on this route") {
                            ForEach(others.prefix(5), id: \.carrier) { item in
                                LabeledContent(
                                    AirlineDatabase.bundled.profile(code: item.carrier)?.airline.name ?? item.carrier,
                                    value: item.record.onTimeShare.map(percent) ?? "")
                            }
                        }
                    }
                } header: {
                    Text(
                        own?.onTimeShare != nil
                            ? "On-time record of \(flight.number)" : "On-time record of \(carrier) on this route")
                } footer: {
                    OnTimeFooter(database: database)
                }
            }
        }
    }
}

/// An airline's record over all its flights the data covers.
public struct AirlineOnTimeSection: View {
    private let carrier: String
    private let database: OnTimeDatabase

    public init(carrier: String, database: OnTimeDatabase = .bundled) {
        self.carrier = carrier
        self.database = database
    }

    public var body: some View {
        if let record = database.airline(carrier), record.onTimeShare != nil {
            Section {
                OnTimeRows(record: record)
            } header: {
                Text("On-time record")
            } footer: {
                OnTimeFooter(database: database)
            }
        }
    }
}

/// An airport's record for the flights of US airlines leaving and arriving there.
public struct AirportOnTimeSection: View {
    private let code: String
    private let database: OnTimeDatabase

    public init(code: String, database: OnTimeDatabase = .bundled) {
        self.code = code
        self.database = database
    }

    public var body: some View {
        let leaving = database.departures(from: code)
        let arriving = database.arrivals(at: code)
        if leaving?.departedOnTimeShare != nil || arriving?.onTimeShare != nil {
            Section {
                if let share = leaving?.departedOnTimeShare {
                    LabeledContent("Departures on time", value: percent(share))
                }
                if let share = arriving?.onTimeShare {
                    LabeledContent("Arrivals on time", value: percent(share))
                }
                if let share = leaving?.cancelledShare {
                    LabeledContent("Departures cancelled", value: percent(share))
                }
            } header: {
                Text("On-time record")
            } footer: {
                OnTimeFooter(database: database)
            }
        }
    }
}
