import Foundation

/// How a set of flights actually went, counted by the US Department of Transportation.
public struct OnTimeRecord: Hashable, Sendable {
    public var scheduled = 0
    public var cancelled = 0
    public var diverted = 0
    /// Flights that arrived where they were going.
    public var arrived = 0
    /// Of those, arrivals 15 or more minutes after schedule, which is what the DOT counts as late.
    public var late = 0
    public var departed = 0
    public var departedLate = 0
    /// Total minutes of the late arrivals.
    public var lateMinutes = 0

    public init() {}

    mutating func add(_ other: OnTimeRecord) {
        scheduled += other.scheduled
        cancelled += other.cancelled
        diverted += other.diverted
        arrived += other.arrived
        late += other.late
        departed += other.departed
        departedLate += other.departedLate
        lateMinutes += other.lateMinutes
    }

    /// Of flights that arrived, the share that were not late. Nil without enough flights to say.
    public var onTimeShare: Double? { arrived >= 20 ? Double(arrived - late) / Double(arrived) : nil }
    public var departedOnTimeShare: Double? {
        departed >= 20 ? Double(departed - departedLate) / Double(departed) : nil
    }
    public var cancelledShare: Double? { scheduled >= 20 ? Double(cancelled) / Double(scheduled) : nil }
    /// Minutes late, on average, when late.
    public var averageLateMinutes: Int? { late > 0 ? Int((Double(lateMinutes) / Double(late)).rounded()) : nil }
}

/// The bundled table of on-time records, from `scripts/build_ontime.py`. It covers flights of US airlines inside, into
/// and out of the United States over one stretch of months, and says nothing of other flights.
public struct OnTimeDatabase: Sendable {
    public struct Period: Hashable, Sendable {
        public var first: String
        public var last: String
    }

    public private(set) var period: Period?
    private var flights: [String: OnTimeRecord] = [:]
    private var airlines: [String: OnTimeRecord] = [:]
    private var departures: [String: OnTimeRecord] = [:]
    private var arrivals: [String: OnTimeRecord] = [:]
    private var routes: [String: [String: OnTimeRecord]] = [:]

    public static let bundled: OnTimeDatabase = {
        guard let url = Bundle.module.url(forResource: "ontime", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return OnTimeDatabase(tsv: "") }
        return OnTimeDatabase(tsv: text)
    }()

    public var isEmpty: Bool { flights.isEmpty }

    public init(tsv: String) {
        for line in tsv.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            if f.first == "#period", f.count == 3 {
                period = Period(first: f[1], last: f[2])
                continue
            }
            guard f.count == 13 else { continue }
            let n = f[5...].compactMap { Int($0) }
            guard n.count == 8 else { continue }
            var record = OnTimeRecord()
            record.scheduled = n[0]
            record.cancelled = n[1]
            record.diverted = n[2]
            record.arrived = n[3]
            record.late = n[4]
            record.departed = n[5]
            record.departedLate = n[6]
            record.lateMinutes = n[7]
            switch f[0] {
            case "F":
                flights[Self.key(f[1], f[2], f[3], f[4])] = record
                routes[Self.routeKey(f[3], f[4]), default: [:]][f[1], default: OnTimeRecord()].add(record)
            case "A": airlines[f[1]] = record
            case "P": departures[f[3]] = record
            case "Q": arrivals[f[4]] = record
            default: break
            }
        }
    }

    private static func key(_ carrier: String, _ number: String, _ origin: String, _ dest: String) -> String {
        "\(carrier) \(number) \(origin)\(dest)"
    }

    private static func routeKey(_ origin: String, _ dest: String) -> String { origin + dest }

    /// One flight number on one route, such as AS 65 from ANC to SEA.
    public func flight(carrier: String, number: Int, origin: String, destination: String) -> OnTimeRecord? {
        flights[Self.key(carrier.uppercased(), String(number), origin.uppercased(), destination.uppercased())]
    }

    /// An airline's flights on a route, all numbers together.
    public func route(carrier: String, origin: String, destination: String) -> OnTimeRecord? {
        routes[Self.routeKey(origin.uppercased(), destination.uppercased())]?[carrier.uppercased()]
    }

    /// Each airline's record on a route, best first.
    public func airlines(origin: String, destination: String) -> [(carrier: String, record: OnTimeRecord)] {
        (routes[Self.routeKey(origin.uppercased(), destination.uppercased())] ?? [:])
            .filter { $0.value.onTimeShare != nil }
            .map { (carrier: $0.key, record: $0.value) }
            .sorted { ($0.record.onTimeShare ?? 0) > ($1.record.onTimeShare ?? 0) }
    }

    public func airline(_ carrier: String) -> OnTimeRecord? { airlines[carrier.uppercased()] }
    public func departures(from airport: String) -> OnTimeRecord? { departures[airport.uppercased()] }
    public func arrivals(at airport: String) -> OnTimeRecord? { arrivals[airport.uppercased()] }

    /// The flight number's digits, as the DOT writes them: no leading zeros, and no letters.
    public static func number(of flight: String, carrier: String) -> Int? {
        let text = flight.uppercased().filter { !$0.isWhitespace }
        guard text.hasPrefix(carrier.uppercased()) else { return nil }
        let digits = text.dropFirst(carrier.count)
        return digits.isEmpty || !digits.allSatisfy(\.isNumber) ? nil : Int(digits)
    }
}
