import Foundation

/// What the bundled table knows about one airline.
public struct AirlineProfile: Hashable, Sendable, Identifiable {
    public var airline: Airline
    /// IATA codes of the airline's hubs.
    public var hubs: [String]
    public var website: URL?

    public var id: String { airline.icao ?? airline.name }

    public init(airline: Airline, hubs: [String] = [], website: URL? = nil) {
        self.airline = airline
        self.hubs = hubs
        self.website = website
    }
}

/// The bundled table of airlines with an ICAO code, from Wikidata. See `scripts/build_airlines.py`.
public struct AirlineDatabase: Sendable {
    private struct Entry: Sendable {
        var profile: AirlineProfile
        /// Airlines written about in more languages rank higher.
        var rank: Int
        var searchName: String
        var searchCallsign: String
    }

    private let entries: [Entry]
    private let byICAO: [String: Int]
    /// IATA codes are shared and reused, so each points at the best known airline using it.
    private let byIATA: [String: Int]

    public var count: Int { entries.count }

    /// Parsed on first use. Empty only if the resource is missing, which the tests guard against.
    public static let bundled: AirlineDatabase = {
        guard let url = Bundle.module.url(forResource: "airlines", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return AirlineDatabase(tsv: "") }
        return AirlineDatabase(tsv: text)
    }()

    /// Columns: ICAO, IATA, name, radio callsign, country, hubs, website, rank.
    public init(tsv: String) {
        var entries: [Entry] = []
        var byICAO: [String: Int] = [:]
        var byIATA: [String: Int] = [:]
        for line in tsv.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 8, f[0].count == 3 else { continue }
            let rank = Int(f[7]) ?? 0
            let profile = AirlineProfile(
                airline: Airline(
                    iata: f[1].nonBlank, icao: f[0], name: f[2], country: f[4].nonBlank,
                    radioCallsign: f[3].nonBlank),
                hubs: f[5].split(separator: ",").map(String.init),
                website: f[6].nonBlank.flatMap(URL.init(string:)))
            byICAO[f[0]] = entries.count
            if !f[1].isEmpty, byIATA[f[1]].map({ entries[$0].rank < rank }) ?? true {
                byIATA[f[1]] = entries.count
            }
            entries.append(
                Entry(profile: profile, rank: rank, searchName: Self.fold(f[2]), searchCallsign: Self.fold(f[3])))
        }
        self.entries = entries
        self.byICAO = byICAO
        self.byIATA = byIATA
    }

    /// Looks up a three letter ICAO code or a two character IATA code.
    public func profile(code: String) -> AirlineProfile? {
        let code = code.trimmingCharacters(in: .whitespaces).uppercased()
        let index = code.count == 2 ? byIATA[code] : byICAO[code]
        return index.map { entries[$0].profile }
    }

    /// The entry for an airline described elsewhere, going by its ICAO code when it has one.
    public func profile(for airline: Airline) -> AirlineProfile? {
        if let icao = airline.icao { return profile(code: icao) }
        return airline.iata.flatMap { profile(code: $0) }
    }

    /// Matches codes, name and radio callsign. Exact codes come first, then name prefixes, then better known airlines.
    public func search(_ text: String, limit: Int = 10) -> [AirlineProfile] {
        let query = Self.fold(text.trimmingCharacters(in: .whitespaces))
        guard query.count >= 2 else { return [] }
        let code = query.uppercased()
        let scored: [(score: Int, entry: Entry)] = entries.compactMap { entry in
            let score: Int
            if entry.profile.airline.icao == code || entry.profile.airline.iata == code {
                score = 4
            } else if entry.searchName.hasPrefix(query) {
                score = 3
            } else if query.count >= 3 && entry.searchCallsign.hasPrefix(query) {
                score = 2
            } else if query.count >= 3 && entry.searchName.contains(" " + query) {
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
            .map(\.entry.profile)
    }

    /// Callsigns for a flight written with the airline's name, such as `Alaska 65` or `Speedbird 12`.
    public func callsigns(forFlight text: String, limit: Int = 2) -> [String] {
        let folded = Self.fold(text.trimmingCharacters(in: .whitespaces))
        guard let match = folded.wholeMatch(of: /(.*[^0-9 ]) +([0-9]{1,4})/) else { return [] }
        let name = String(match.1)
        // Shorter than this it's a code, which `SearchTerm` reads.
        guard name.count >= 3 else { return [] }
        return
            entries
            .filter { $0.searchName == name || $0.searchName.hasPrefix(name + " ") || $0.searchCallsign == name }
            .sorted { $0.rank > $1.rank }
            .prefix(limit)
            .compactMap { $0.profile.airline.icao.map { $0 + String(match.2) } }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }
}

extension FlightDataProvider {
    /// Airborne aircraft anywhere flying under an airline's callsigns. This asks for all traffic, so it costs more
    /// than other lookups, and `isComplete` is false when the feeds could only cover part of the world.
    public func aircraft(ofAirline icao: String) async throws -> AircraftSnapshot {
        var snapshot = try await snapshot(in: .world)
        snapshot.aircraft = snapshot.aircraft
            .filter { !$0.onGround && $0.callsign.flatMap(SearchTerm.airlineDesignator(inCallsign:)) == icao }
            .sorted { ($0.callsign ?? "") < ($1.callsign ?? "") }
        return snapshot
    }
}
