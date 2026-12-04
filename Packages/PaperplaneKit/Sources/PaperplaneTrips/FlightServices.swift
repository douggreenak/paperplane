import CoreLocation
import Foundation
import MapKit
import PaperplaneAirports
import PaperplaneCore

/// What the My Flights screens need from outside.
public struct FlightServices: Sendable {
    public var tracker: FlightTracker
    public var airportPages: AirportServices
    public var airports: AirportDatabase
    /// For airports the bundled table has no time zone for.
    public var timeZone: @Sendable (Coordinate) async -> String?

    public init(
        tracker: FlightTracker,
        airportPages: AirportServices,
        airports: AirportDatabase = .bundled,
        timeZone: @escaping @Sendable (Coordinate) async -> String? = { await FlightServices.lookUpTimeZone($0) }
    ) {
        self.tracker = tracker
        self.airportPages = airportPages
        self.airports = airports
        self.timeZone = timeZone
    }

    public static func lookUpTimeZone(_ coordinate: Coordinate) async -> String? {
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        guard let request = MKReverseGeocodingRequest(location: location) else { return nil }
        return try? await request.mapItems.first?.timeZone?.identifier
    }

    /// The airport with its time zone filled in, when that can be found.
    func complete(_ airport: Airport) async -> Airport {
        guard airport.timeZoneIdentifier == nil else { return airport }
        var airport = airport
        airport.timeZoneIdentifier = await timeZone(airport.coordinate)
        return airport
    }

    /// Prefers the bundled record, which has the time zone and a consistent name.
    func resolve(_ airport: Airport) async -> Airport {
        let known = [airport.icao, airport.iata].compactMap { $0 }.lazy.compactMap { airports.airport(code: $0) }.first
        return await complete(known ?? airport)
    }
}

/// A stored flight together with its decoded value.
public struct FlightItem: Identifiable {
    public let record: FollowedFlight
    public let flight: Flight

    public var id: UUID { flight.id }

    /// Nil when the stored payload can't be read.
    public init?(_ record: FollowedFlight) {
        guard let flight = try? record.flight() else { return nil }
        self.record = record
        self.flight = flight
    }
}

/// Upcoming flights soonest first, past flights most recent first.
public struct FlightSections {
    public var upcoming: [FlightItem]
    public var past: [FlightItem]

    public init(_ records: [FollowedFlight], now: Date) {
        let items = records.compactMap(FlightItem.init).sorted { $0.record.departure < $1.record.departure }
        upcoming = items.filter { !$0.flight.isPast(at: now) }
        past = items.filter { $0.flight.isPast(at: now) }.reversed()
    }
}
