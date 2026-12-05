import Foundation

// The messages between the app and a Paperplane server. The wire format is described in `Server/openapi.yaml`, which is
// what another client would follow.

public enum ServerAPI {
    public static let version = 1

    /// Dates travel as ISO 8601 text.
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// The part of a followed flight that belongs to the user and is kept the same on every device.
public struct SyncFlight: Codable, Hashable, Sendable {
    public var flight: Flight
    public var notes: String
    public var tripName: String?

    public init(flight: Flight, notes: String = "", tripName: String? = nil) {
        self.flight = flight
        self.notes = notes
        self.tripName = tripName
    }

    /// Equality as the server sees it. Times lose their fractions of a second on the way.
    public func matches(_ other: SyncFlight) -> Bool {
        let encoder = ServerAPI.encoder()
        guard let mine = try? encoder.encode(self), let theirs = try? encoder.encode(other) else { return false }
        return mine == theirs
    }
}

public struct SyncChange: Codable, Hashable, Sendable {
    public var id: UUID
    /// The revision of the copy this change was made to. Nil for a flight the server hasn't sent us.
    public var base: Int?
    /// Nil deletes the flight.
    public var value: SyncFlight?

    public init(id: UUID, base: Int?, value: SyncFlight?) {
        self.id = id
        self.base = base
        self.value = value
    }
}

public struct SyncRecord: Codable, Hashable, Sendable {
    public var id: UUID
    public var revision: Int
    /// Nil when it has been deleted.
    public var value: SyncFlight?

    public init(id: UUID, revision: Int, value: SyncFlight?) {
        self.id = id
        self.revision = revision
        self.value = value
    }
}

public struct SyncRequest: Codable, Sendable {
    /// The last revision already seen, or 0 for everything.
    public var since: Int
    /// The server those revisions came from. A different server is told everything.
    public var serverID: String?
    public var changes: [SyncChange]

    public init(since: Int, serverID: String?, changes: [SyncChange]) {
        self.since = since
        self.serverID = serverID
        self.changes = changes
    }
}

public struct SyncResponse: Codable, Sendable {
    public var serverID: String
    public var revision: Int
    public var records: [SyncRecord]

    public init(serverID: String, revision: Int, records: [SyncRecord]) {
        self.serverID = serverID
        self.revision = revision
        self.records = records
    }
}

public struct DelayPrediction: Codable, Hashable, Sendable {
    public enum Confidence: String, Codable, Sendable {
        case low, medium
    }

    /// Seconds of departure delay expected. Zero means nothing suggests one.
    public var delay: TimeInterval
    public var confidence: Confidence
    public var reasons: [String]
    public var madeAt: Date

    public init(delay: TimeInterval, confidence: Confidence, reasons: [String], madeAt: Date) {
        self.delay = delay
        self.confidence = confidence
        self.reasons = reasons
        self.madeAt = madeAt
    }
}

/// What the server has seen of one followed flight.
public struct FlightObservation: Codable, Hashable, Sendable {
    public var flightID: UUID
    /// The last aircraft position received.
    public var aircraft: AircraftState?
    /// When it was first seen in the air, and where that was close enough to the origin to call it the departure.
    public var departed: Date?
    public var landed: Date?
    /// True when the landing was inferred from the signal ending low beside the destination.
    public var landingIsAssumed: Bool
    public var estimatedArrival: Date?
    public var divertedTo: Coordinate?
    public var prediction: DelayPrediction?
    public var checked: Date?

    public init(flightID: UUID) {
        self.flightID = flightID
        landingIsAssumed = false
    }
}

public struct ServerEvent: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        case departed, landed, diverted, arrivalChanged, delayExpected, airportNotice, connectionAtRisk
    }

    public var sequence: Int
    public var flightID: UUID
    public var time: Date
    public var kind: Kind
    public var title: String
    public var detail: String

    public var id: Int { sequence }

    public init(sequence: Int = 0, flightID: UUID, time: Date, kind: Kind, title: String, detail: String) {
        self.sequence = sequence
        self.flightID = flightID
        self.time = time
        self.kind = kind
        self.title = title
        self.detail = detail
    }
}

public struct EventPage: Codable, Sendable {
    public var serverID: String
    public var latest: Int
    public var events: [ServerEvent]

    public init(serverID: String, latest: Int, events: [ServerEvent]) {
        self.serverID = serverID
        self.latest = latest
        self.events = events
    }
}

public struct ShareLink: Codable, Hashable, Sendable {
    /// Where the public page is, relative to the server's address.
    public var path: String
    public var expires: Date

    public init(path: String, expires: Date) {
        self.path = path
        self.expires = expires
    }
}

public struct HistoryAircraft: Codable, Hashable, Sendable, Identifiable {
    public var icao24: String
    public var callsign: String?
    public var latitude: Double
    public var longitude: Double
    /// Meters.
    public var altitude: Double?
    public var track: Double?
    public var onGround: Bool

    public var id: String { icao24 }
    public var coordinate: Coordinate { Coordinate(latitude: latitude, longitude: longitude) }

    public init(_ state: AircraftState) {
        icao24 = state.id.value
        callsign = state.callsign
        latitude = state.coordinate.latitude
        longitude = state.coordinate.longitude
        altitude = state.altitude
        track = state.track
        onGround = state.onGround
    }
}

/// The traffic received in a recorded area at one moment.
public struct HistoryFrame: Codable, Hashable, Sendable {
    public var time: Date
    public var aircraft: [HistoryAircraft]

    public init(time: Date, aircraft: [HistoryAircraft]) {
        self.time = time
        self.aircraft = aircraft
    }
}

public struct HistoryPage: Codable, Sendable {
    public var frames: [HistoryFrame]
    /// True when there were more frames than were sent, so these are an even sample.
    public var isSampled: Bool

    public init(frames: [HistoryFrame], isSampled: Bool) {
        self.frames = frames
        self.isSampled = isSampled
    }
}

public struct TrackHistory: Codable, Sendable {
    public var points: [TrackPoint]

    public init(points: [TrackPoint]) {
        self.points = points
    }
}

public struct AccuracyReport: Codable, Hashable, Sendable {
    /// Predictions whose flight has since been seen departing.
    public var scored: Int
    /// Seconds.
    public var meanError: TimeInterval?
    public var withinFifteenMinutes: Int

    public init(scored: Int, meanError: TimeInterval?, withinFifteenMinutes: Int) {
        self.scored = scored
        self.meanError = meanError
        self.withinFifteenMinutes = withinFifteenMinutes
    }
}

public struct ServerStatus: Codable, Sendable {
    public var apiVersion: Int
    public var serverID: String
    public var started: Date
    public var flights: Int
    public var lastCheck: Date?
    public var lastError: String?
    public var recordsTraffic: Bool
    public var historyBytes: Int
    public var accuracy: AccuracyReport

    public init(
        apiVersion: Int, serverID: String, started: Date, flights: Int, lastCheck: Date?, lastError: String?,
        recordsTraffic: Bool, historyBytes: Int, accuracy: AccuracyReport
    ) {
        self.apiVersion = apiVersion
        self.serverID = serverID
        self.started = started
        self.flights = flights
        self.lastCheck = lastCheck
        self.lastError = lastError
        self.recordsTraffic = recordsTraffic
        self.historyBytes = historyBytes
        self.accuracy = accuracy
    }
}
