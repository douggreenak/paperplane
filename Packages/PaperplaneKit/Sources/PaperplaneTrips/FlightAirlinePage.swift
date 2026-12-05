import PaperplaneAirports
import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

/// An airline page with the user's own record with that airline.
struct FlightAirlinePage: View {
    @Query private var records: [FollowedFlight]
    let profile: AirlineProfile
    let services: FlightServices
    let units: UnitSystem

    var body: some View {
        let history = AirlineHistory(records.compactMap { try? $0.flight() }, airline: profile.airline)
        AirlinePage(
            profile: profile, provider: services.airportPages.traffic, airports: services.airportPages.airports
        ) { airport in
            NavigationLink(value: airport) { AirportRow(airport: airport) }
        } extra: {
            if !history.flights.isEmpty {
                Section {
                    LabeledContent("Flights flown", value: history.flights.count.formatted())
                    LabeledContent("Distance", value: FlightFormat.distance(history.distance, units: units))
                    if let average = history.averageDelay {
                        LabeledContent("On time", value: "\(history.onTime) of \(history.timed)")
                        LabeledContent(
                            "Average arrival",
                            value: abs(average) < 60
                                ? "On time"
                                : "\(FlightFormat.duration(abs(average))) \(average > 0 ? "late" : "early")")
                    }
                } header: {
                    Text("Your flights")
                } footer: {
                    Text(
                        history.timed == 0
                            ? "None of these has a recorded arrival time to judge punctuality by."
                            : "Punctuality counts only your flights with a recorded arrival time. "
                                + "Under 15 minutes late counts as on time.")
                }
            }
        }
    }
}
