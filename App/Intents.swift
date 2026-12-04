import AppIntents
import PaperplaneCore
import PaperplaneTrips
import SwiftData

private enum IntentFlights {
    @MainActor
    static func upcoming() throws -> [GlanceFlight] {
        let store = FlightStore(context: PaperplaneApp.sharedContainer.mainContext)
        return try store.flights().compactMap { (try? $0.flight()).flatMap(GlanceFlight.init) }
    }
}

struct NextFlightIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Flight"
    static let description = IntentDescription("Says when your next flight leaves.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        guard let flight = GlanceFlight.next(in: try IntentFlights.upcoming(), at: .now) else {
            let answer = "You have no upcoming flights in Paperplane."
            return .result(value: answer, dialog: "\(answer)")
        }
        let day = flight.departure.formatted(.dateTime.weekday(.wide).month().day())
        let answer =
            flight.departure > .now
            ? "\(flight.number), \(flight.origin) to \(flight.destination), departs \(day) at \(flight.departureText)."
            : "\(flight.number) to \(flight.destination) is due to arrive at \(flight.arrivalText)."
        return .result(value: answer, dialog: "\(answer)")
    }
}

struct AddFlightIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Flight"
    static let description = IntentDescription("Opens Paperplane to add a flight.")
    static let supportedModes: IntentModes = .foreground

    @Parameter(title: "Flight number")
    var number: String?

    @MainActor
    func perform() async throws -> some IntentResult {
        AppRouter.shared.addFlight(number: number ?? "")
        return .result()
    }
}

struct PaperplaneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextFlightIntent(),
            phrases: ["When is my next flight in \(.applicationName)", "My next \(.applicationName) flight"],
            shortTitle: "Next Flight", systemImageName: "airplane.departure")
        AppShortcut(
            intent: AddFlightIntent(), phrases: ["Add a flight to \(.applicationName)"], shortTitle: "Add Flight",
            systemImageName: "plus")
    }
}
