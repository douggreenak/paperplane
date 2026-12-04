import Foundation

/// A 24-bit ICAO transponder address, lowercase hex. Non-ICAO addresses carry a `~` prefix.
public struct ICAO24: Codable, Hashable, Sendable, CustomStringConvertible {
    public let value: String

    public init?(_ raw: String) {
        let lower = raw.trimmingCharacters(in: .whitespaces).lowercased()
        let hex = lower.hasPrefix("~") ? lower.dropFirst() : lower[...]
        guard hex.count == 6, hex.allSatisfy(\.isHexDigit) else { return nil }
        value = lower
    }

    public var description: String { value }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let parsed = ICAO24(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Invalid ICAO24: \(raw)")
        }
        self = parsed
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

public enum AircraftCategory: String, Codable, CaseIterable, Sendable {
    case light
    case small
    case large
    case heavy
    case highPerformance
    case rotorcraft
    case glider
    case lighterThanAir
    case unmanned
    case surfaceVehicle
    case unknown
}

public struct Aircraft: Codable, Hashable, Sendable, Identifiable {
    public var icao24: ICAO24
    public var registration: String?
    /// ICAO type designator, for example `B77W`.
    public var typeCode: String?
    public var category: AircraftCategory
    /// Nil when the feed doesn't say.
    public var isMilitary: Bool?

    public var id: ICAO24 { icao24 }

    public init(
        icao24: ICAO24,
        registration: String? = nil,
        typeCode: String? = nil,
        category: AircraftCategory = .unknown,
        isMilitary: Bool? = nil
    ) {
        self.icao24 = icao24
        self.registration = registration
        self.typeCode = typeCode
        self.category = category
        self.isMilitary = isMilitary
    }
}

/// One aircraft as last observed. All quantities are SI.
public struct AircraftState: Codable, Hashable, Sendable, Identifiable {
    public var aircraft: Aircraft
    public var callsign: String?
    public var coordinate: Coordinate
    public var altitude: Double?
    public var groundSpeed: Double?
    /// Degrees clockwise from true north.
    public var track: Double?
    public var verticalRate: Double?
    public var onGround: Bool
    public var squawk: String?
    public var originCountry: String?
    /// When `coordinate` was measured.
    public var positionTime: Date
    public var source: ProviderID

    public var id: ICAO24 { aircraft.icao24 }

    public init(
        aircraft: Aircraft,
        callsign: String? = nil,
        coordinate: Coordinate,
        altitude: Double? = nil,
        groundSpeed: Double? = nil,
        track: Double? = nil,
        verticalRate: Double? = nil,
        onGround: Bool = false,
        squawk: String? = nil,
        originCountry: String? = nil,
        positionTime: Date,
        source: ProviderID
    ) {
        self.aircraft = aircraft
        self.callsign = callsign
        self.coordinate = coordinate
        self.altitude = altitude
        self.groundSpeed = groundSpeed
        self.track = track
        self.verticalRate = verticalRate
        self.onGround = onGround
        self.squawk = squawk
        self.originCountry = originCountry
        self.positionTime = positionTime
        self.source = source
    }

    /// Dead-reckoned position at `date`. Extrapolation is capped so a stale contact doesn't drift away.
    public func projectedCoordinate(at date: Date, maximumAge: TimeInterval = 60) -> Coordinate {
        guard !onGround, let groundSpeed, let track else { return coordinate }
        let elapsed = min(max(0, date.timeIntervalSince(positionTime)), maximumAge)
        return coordinate.moved(by: groundSpeed * elapsed, bearing: track)
    }

    /// Takes the newer observation and fills its missing fields from the older one.
    public func merged(with other: AircraftState) -> AircraftState {
        let (newer, older) = positionTime >= other.positionTime ? (self, other) : (other, self)
        var result = newer
        result.callsign = newer.callsign ?? older.callsign
        result.altitude = newer.altitude ?? (newer.onGround ? nil : older.altitude)
        result.groundSpeed = newer.groundSpeed ?? older.groundSpeed
        result.track = newer.track ?? older.track
        result.verticalRate = newer.verticalRate ?? older.verticalRate
        result.squawk = newer.squawk ?? older.squawk
        result.originCountry = newer.originCountry ?? older.originCountry
        result.aircraft.registration = newer.aircraft.registration ?? older.aircraft.registration
        result.aircraft.typeCode = newer.aircraft.typeCode ?? older.aircraft.typeCode
        result.aircraft.isMilitary = newer.aircraft.isMilitary ?? older.aircraft.isMilitary
        if newer.aircraft.category == .unknown {
            result.aircraft.category = older.aircraft.category
        }
        return result
    }
}

public struct TrackPoint: Codable, Hashable, Sendable {
    public var time: Date
    public var coordinate: Coordinate
    public var altitude: Double?
    public var groundSpeed: Double?

    public init(time: Date, coordinate: Coordinate, altitude: Double? = nil, groundSpeed: Double? = nil) {
        self.time = time
        self.coordinate = coordinate
        self.altitude = altitude
        self.groundSpeed = groundSpeed
    }
}

public struct Track: Codable, Hashable, Sendable {
    public var icao24: ICAO24
    public var points: [TrackPoint]

    public init(icao24: ICAO24, points: [TrackPoint] = []) {
        self.icao24 = icao24
        self.points = points
    }

    /// Both tracks' points in time order, keeping one point per instant.
    public func merged(with other: Track) -> Track {
        guard other.icao24 == icao24 else { return self }
        var byTime: [Date: TrackPoint] = [:]
        for point in other.points + points { byTime[point.time] = point }
        return Track(icao24: icao24, points: byTime.values.sorted { $0.time < $1.time })
    }

    /// Appends the state's position if it is newer than the last point.
    public mutating func append(_ state: AircraftState, limit: Int = 2000) {
        guard state.id == icao24 else { return }
        if let last = points.last, state.positionTime <= last.time { return }
        points.append(
            TrackPoint(
                time: state.positionTime,
                coordinate: state.coordinate,
                altitude: state.altitude,
                groundSpeed: state.groundSpeed
            )
        )
        if points.count > limit {
            points.removeFirst(points.count - limit)
        }
    }
}
