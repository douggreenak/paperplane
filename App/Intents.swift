import AppIntents
import PaperplaneCore
import PaperplaneTrips
import SwiftData

private enum IntentFlights {
    @MainActor
    static func all() throws -> [GlanceFlight] {
        let store = FlightStore(context: PaperplaneApp.sharedContainer.mainContext)
        return try store.flights().compactMap { (try? $0.flight()).flatMap(GlanceFlight.init) }
    }
}

/// A stored flight, as Shortcuts sees it.
struct FlightEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Flight"
    static let defaultQuery = FlightEntityQuery()

    let id: UUID
    @Property(title: "Flight number")
    var number: String
    @Property(title: "From")
    var origin: String
    @Property(title: "To")
    var destination: String
    @Property(title: "Departure")
    var departure: Date
    @Property(title: "Arrival")
    var arrival: Date

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(number) \(origin) → \(destination)",
            subtitle: "\(departure.formatted(date: .abbreviated, time: .shortened))")
    }

    init(_ flight: GlanceFlight) {
        id = flight.id
        number = flight.number
        origin = flight.origin
        destination = flight.destination
        departure = flight.departure
        arrival = flight.arrival
    }
}

struct FlightEntityQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [FlightEntity] {
        try IntentFlights.all().filter { identifiers.contains($0.id) }.map(FlightEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [FlightEntity] {
        FlightAnswers.upcoming(try IntentFlights.all(), at: .now).map(FlightEntity.init)
    }
}

struct NextFlightIntent: AppIntent {
    static let title: LocalizedStringResource = "Next Flight"
    static let description = IntentDescription("Says when your next flight leaves.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let answer =
            GlanceFlight.next(in: try IntentFlights.all(), at: .now).map { FlightAnswers.status($0, at: .now) }
            ?? "You have no upcoming flights in Paperplane."
        return .result(value: answer, dialog: "\(answer)")
    }
}

struct UpcomingFlightsIntent: AppIntent {
    static let title: LocalizedStringResource = "Upcoming Flights"
    static let description = IntentDescription("Lists your upcoming flights, soonest first.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<[FlightEntity]> {
        let flights = try IntentFlights.all()
        return .result(
            value: FlightAnswers.upcoming(flights, at: .now).map(FlightEntity.init),
            dialog: "\(FlightAnswers.list(flights, at: .now))")
    }
}

struct FlightStatusIntent: AppIntent {
    static let title: LocalizedStringResource = "Flight Status"
    static let description = IntentDescription("Says what one of your flights should be doing, from the times entered.")

    @Parameter(title: "Flight")
    var flight: FlightEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<String> {
        let answer =
            try IntentFlights.all().first { $0.id == flight.id }.map { FlightAnswers.status($0, at: .now) }
            ?? "That flight is no longer in Paperplane."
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

enum LogFlightError: Error, CustomLocalizedStringResourceConvertible {
    case airport(String)
    case details

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .airport(let code): "Paperplane doesn't know the airport \(code)."
        case .details: "Check the flight number, airports and times."
        }
    }
}

/// Saves a complete flight without opening the app, for automations.
struct LogFlightIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Flight"
    static let description = IntentDescription(
        "Saves a flight without opening Paperplane. Give times as the clock reads at each airport.")

    @Parameter(title: "Flight number")
    var number: String
    @Parameter(title: "From", description: "Airport code")
    var origin: String
    @Parameter(title: "To", description: "Airport code")
    var destination: String
    @Parameter(title: "Departure", description: "Local time at the departure airport")
    var departure: Date
    @Parameter(title: "Arrival", description: "Local time at the arrival airport. Estimated when left out")
    var arrival: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$number) from \(\.$origin) to \(\.$destination) departing \(\.$departure)") {
            \.$arrival
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<FlightEntity> {
        // Shortcuts hands over an instant; what the person typed is its reading on this device's clock.
        func wall(_ date: Date) -> Date { WallClock.wall(from: date, in: .current) }
        let flight: Flight
        do {
            flight = try QuickFlight(
                number: number, origin: origin, destination: destination, departureWall: wall(departure),
                arrivalWall: arrival.map(wall)
            ).flight()
        } catch QuickFlight.Failure.unknownAirport(let code) {
            throw LogFlightError.airport(code)
        } catch {
            throw LogFlightError.details
        }
        guard let saved = GlanceFlight(flight) else { throw LogFlightError.details }
        // Running an automation twice shouldn't save the flight twice.
        if let existing = try IntentFlights.all().first(where: {
            $0.number == saved.number && $0.departure == saved.departure && $0.origin == saved.origin
        }) {
            return .result(value: FlightEntity(existing), dialog: "\(existing.number) is already saved.")
        }
        try FlightStore(context: PaperplaneApp.sharedContainer.mainContext).follow(flight)
        return .result(value: FlightEntity(saved), dialog: "Saved \(saved.number) \(saved.route).")
    }
}

struct PaperplaneShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: NextFlightIntent(),
            phrases: ["When is my next flight in \(.applicationName)", "My next \(.applicationName) flight"],
            shortTitle: "Next Flight", systemImageName: "airplane.departure")
        AppShortcut(
            intent: UpcomingFlightsIntent(),
            phrases: ["My upcoming \(.applicationName) flights", "List my flights in \(.applicationName)"],
            shortTitle: "Upcoming Flights", systemImageName: "list.bullet")
        AppShortcut(
            intent: FlightStatusIntent(),
            phrases: ["Check a flight in \(.applicationName)", "\(.applicationName) flight status"],
            shortTitle: "Flight Status", systemImageName: "clock")
        AppShortcut(
            intent: AddFlightIntent(), phrases: ["Add a flight to \(.applicationName)"], shortTitle: "Add Flight",
            systemImageName: "plus")
        AppShortcut(
            intent: LogFlightIntent(), phrases: ["Log a flight in \(.applicationName)"], shortTitle: "Log Flight",
            systemImageName: "square.and.pencil")
    }
}
