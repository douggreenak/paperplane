import Foundation

/// The terminals and gates mapped at one airport.
public struct AirportLayout: Codable, Equatable, Sendable {
    public struct Gate: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var coordinate: Coordinate
    }

    public struct Terminal: Codable, Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String?
        public var outline: [Coordinate]
    }

    public var gates: [Gate]
    public var terminals: [Terminal]

    public init(gates: [Gate] = [], terminals: [Terminal] = []) {
        self.gates = gates
        self.terminals = terminals
    }

    public var isEmpty: Bool { gates.isEmpty && terminals.isEmpty }

    /// The gate a flight's gate text refers to, ignoring spaces, hyphens, case and leading zeros.
    public func gate(named text: String) -> Gate? {
        let wanted = Self.key(text)
        return wanted.isEmpty ? nil : gates.first { Self.key($0.name) == wanted }
    }

    static func key(_ name: String) -> String {
        name.uppercased().filter { $0.isLetter || $0.isNumber }
            .replacingOccurrences(of: "(?<![0-9])0+(?=[0-9])", with: "", options: .regularExpression)
    }
}

public protocol AirportLayoutSource: Sendable {
    func layout(around center: Coordinate) async throws -> AirportLayout
}

/// Terminals and gates from OpenStreetMap (ODbL), through the public Overpass server.
public struct OSMAirportLayout: AirportLayoutSource {
    public static let shared = OSMAirportLayout()
    /// Meters from the airport's reference point.
    static let radius = 5000
    /// Terminals rarely change, and keeping them spares a shared server.
    static let keep: TimeInterval = 30 * 86_400
    private let client: HTTPClient
    private let cache: LayoutCache

    public init(client: HTTPClient? = nil, cacheDirectory: URL? = nil) {
        // Spelled the long way, which Linux also has.
        let caches =
            FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        cache = LayoutCache(directory: cacheDirectory ?? caches.appending(path: "AirportLayouts"))
        // A shared volunteer server: few requests, kept for a day.
        self.client =
            client
            ?? HTTPClient(
                limiter: RateLimiter(minimumInterval: 5, dailyBudget: 100), cacheTTL: 86_400, timeout: 60)
    }

    public func layout(around center: Coordinate) async throws -> AirportLayout {
        if let saved = cache.load(center), saved.age < Self.keep { return saved.layout }
        do {
            let layout = try await fetch(around: center)
            cache.save(layout, for: center)
            return layout
        } catch {
            // An old copy beats nothing.
            if let saved = cache.load(center) { return saved.layout }
            throw error
        }
    }

    private func fetch(around center: Coordinate) async throws -> AirportLayout {
        let around = "(around:\(Self.radius),\(center.latitude),\(center.longitude))"
        let query =
            "[out:json][timeout:40];(node[\"aeroway\"=\"gate\"]\(around);"
            + "way[\"aeroway\"=\"terminal\"]\(around);relation[\"aeroway\"=\"terminal\"]\(around););out geom;"
        let url = URL(string: "https://overpass-api.de/api/interpreter")!
            .appending(queryItems: [URLQueryItem(name: "data", value: query)])
        return try Self.decode(try await client.get(url).body)
    }

    /// Chains pieces that share end points, turning pieces round where needed. A chain that can't be closed is left
    /// out rather than drawn with a line across it.
    static func joined(_ pieces: [[Coordinate]]) -> [[Coordinate]] {
        var remaining = pieces.filter { $0.count >= 2 }
        var rings: [[Coordinate]] = []
        while !remaining.isEmpty {
            var ring = remaining.removeFirst()
            while ring.first != ring.last,
                let index = remaining.firstIndex(where: { $0.first == ring.last || $0.last == ring.last })
            {
                let piece = remaining.remove(at: index)
                ring += (piece.first == ring.last ? piece : piece.reversed()).dropFirst()
            }
            if ring.first == ring.last { rings.append(ring) }
        }
        return rings
    }

    static func decode(_ data: Data) throws -> AirportLayout {
        struct Response: Decodable { var elements: [Element] }
        struct Point: Decodable {
            var lat: Double
            var lon: Double
        }
        struct Member: Decodable {
            var role: String?
            var geometry: [Point?]?
        }
        struct Element: Decodable {
            var type: String
            var id: Int
            var lat: Double?
            var lon: Double?
            var tags: [String: String]?
            var geometry: [Point?]?
            var members: [Member]?
        }
        func outline(_ points: [Point?]?) -> [Coordinate] {
            (points ?? []).compactMap { $0.map { Coordinate(latitude: $0.lat, longitude: $0.lon) } }
        }
        var layout = AirportLayout()
        var names: Set<String> = []
        for element in try JSONDecoder().decode(Response.self, from: data).elements {
            let tags = element.tags ?? [:]
            let key = "\(element.type)/\(element.id)"
            switch tags["aeroway"] {
            case "gate":
                guard let name = tags["ref"] ?? tags["name"], let latitude = element.lat, let longitude = element.lon,
                    names.insert(name).inserted
                else { continue }
                layout.gates.append(
                    .init(id: key, name: name, coordinate: Coordinate(latitude: latitude, longitude: longitude)))
            case "terminal":
                // A relation's outline arrives as separate ways, to be joined end to end.
                let rings =
                    element.type == "relation"
                    ? joined((element.members ?? []).filter { $0.role == "outer" }.map { outline($0.geometry) })
                    : [outline(element.geometry)]
                for (index, ring) in rings.enumerated() where ring.count >= 3 {
                    layout.terminals.append(.init(id: "\(key)/\(index)", name: tags["name"], outline: ring))
                }
            default: continue
            }
        }
        layout.gates.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return layout
    }
}

/// Layouts kept as files, one per place.
struct LayoutCache: Sendable {
    var directory: URL

    private func file(_ center: Coordinate) -> URL {
        directory.appending(path: String(format: "%.4f_%.4f.json", center.latitude, center.longitude))
    }

    func load(_ center: Coordinate) -> (layout: AirportLayout, age: TimeInterval)? {
        let file = file(center)
        guard let data = try? Data(contentsOf: file),
            let layout = try? JSONDecoder().decode(AirportLayout.self, from: data),
            let saved = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else { return nil }
        return (layout, Date.now.timeIntervalSince(saved))
    }

    func save(_ layout: AirportLayout, for center: Coordinate) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? JSONEncoder().encode(layout).write(to: file(center), options: .atomic)
    }
}

/// A made-up terminal for demo mode, previews and tests.
public struct MockAirportLayout: AirportLayoutSource {
    public init() {}

    public func layout(around center: Coordinate) async throws -> AirportLayout {
        let corners = [(-100.0, -200.0), (100, -200), (100, 200), (-100, 200)].map { north, east in
            center.moved(by: north, bearing: 0).moved(by: east, bearing: 90)
        }
        let gates = (1...4).map { number in
            AirportLayout.Gate(
                id: "mock/\(number)", name: "C\(number)",
                coordinate: center.moved(by: 130, bearing: 0).moved(by: Double(number) * 90 - 225, bearing: 90))
        }
        return AirportLayout(gates: gates, terminals: [.init(id: "mock", name: "Main Terminal", outline: corners)])
    }
}
