import Foundation

/// The bundled table of airports that have an IATA code. See `scripts/build_airports.py`.
public struct AirportDatabase: Sendable {
    private struct Entry: Sendable {
        var airport: Airport
        /// Larger and scheduled-service airports rank higher.
        var rank: Int
        var searchName: String
        var searchCity: String
    }

    private let entries: [Entry]
    private let byCode: [String: Int]

    public var count: Int { entries.count }

    /// Parsed on first use. Empty only if the resource is missing, which the tests guard against.
    public static let bundled: AirportDatabase = {
        guard let url = Bundle.module.url(forResource: "airports", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return AirportDatabase(tsv: "") }
        return AirportDatabase(tsv: text)
    }()

    /// Columns: IATA, ICAO, name, city, country, latitude, longitude, time zone, rank, elevation in feet.
    public init(tsv: String) {
        var entries: [Entry] = []
        var byCode: [String: Int] = [:]
        for line in tsv.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 10, let latitude = Double(f[5]), let longitude = Double(f[6]) else { continue }
            let airport = Airport(
                iata: f[0].nonBlank,
                icao: f[1].nonBlank,
                name: f[2],
                city: f[3].nonBlank,
                coordinate: Coordinate(latitude: latitude, longitude: longitude),
                timeZoneIdentifier: f[7].nonBlank,
                country: f[4].nonBlank,
                elevation: Double(f[9]).map { $0 * UnitConversion.metersPerFoot }
            )
            for code in [airport.iata, airport.icao].compactMap({ $0 }) {
                byCode[code] = entries.count
            }
            entries.append(
                Entry(airport: airport, rank: Int(f[8]) ?? 0, searchName: Self.fold(f[2]), searchCity: Self.fold(f[3])))
        }
        self.entries = entries
        self.byCode = byCode
    }

    /// Looks up an IATA or ICAO code.
    public func airport(code: String) -> Airport? {
        byCode[code.trimmingCharacters(in: .whitespaces).uppercased()].map { entries[$0].airport }
    }

    /// The closest airport within `radius` meters.
    public func nearest(to place: Coordinate, within radius: Double = 100_000) -> Airport? {
        var best: (distance: Double, airport: Airport)?
        for entry in entries {
            // A cheap test first: nothing further than this in latitude can be close enough.
            guard abs(entry.airport.coordinate.latitude - place.latitude) <= radius / 100_000 else { continue }
            let distance = place.distance(to: entry.airport.coordinate)
            if distance <= radius && distance < best?.distance ?? .infinity { best = (distance, entry.airport) }
        }
        return best?.airport
    }

    /// Matches codes, city and name. Exact codes come first, then prefixes, then larger airports.
    public func search(_ text: String, limit: Int = 25) -> [Airport] {
        let query = Self.fold(text.trimmingCharacters(in: .whitespaces))
        guard query.count >= 2 else { return [] }
        let code = query.uppercased()
        let scored: [(score: Int, entry: Entry)] = entries.compactMap { entry in
            let score: Int
            if entry.airport.iata == code || entry.airport.icao == code {
                score = 4
            } else if entry.searchCity.hasPrefix(query) {
                score = 3
            } else if entry.searchName.hasPrefix(query) {
                score = 2
            } else if entry.searchName.contains(query) || entry.searchCity.contains(query) {
                score = 1
            } else {
                return nil
            }
            return (score, entry)
        }
        return
            scored
            .sorted {
                ($0.score, $0.entry.rank, $1.entry.searchName) > ($1.score, $1.entry.rank, $0.entry.searchName)
            }
            .prefix(limit)
            .map(\.entry.airport)
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}
