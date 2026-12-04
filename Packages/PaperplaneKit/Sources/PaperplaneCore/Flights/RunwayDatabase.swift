import Foundation

public struct Runway: Hashable, Sendable {
    /// Both ends, such as `07L/25R`.
    public var name: String
    /// Meters.
    public var length: Double?
    public var width: Double?
    public var surface: String?
    public var isLighted: Bool
}

/// Open runways of the bundled airports, keyed by IATA code.
public struct RunwayDatabase: Sendable {
    private let runways: [String: [Runway]]

    public static let bundled: RunwayDatabase = {
        guard let url = Bundle.module.url(forResource: "runways", withExtension: "tsv"),
            let text = try? String(contentsOf: url, encoding: .utf8)
        else { return RunwayDatabase(tsv: "") }
        return RunwayDatabase(tsv: text)
    }()

    /// Columns: IATA, name, length in feet, width in feet, surface, lighted.
    public init(tsv: String) {
        var runways: [String: [Runway]] = [:]
        for line in tsv.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard f.count == 6 else { continue }
            runways[f[0], default: []].append(
                Runway(
                    name: f[1],
                    length: Double(f[2]).map { $0 * UnitConversion.metersPerFoot },
                    width: Double(f[3]).map { $0 * UnitConversion.metersPerFoot },
                    surface: f[4].nonBlank,
                    isLighted: f[5] == "1"
                ))
        }
        self.runways = runways
    }

    /// Longest first.
    public func runways(at airport: Airport) -> [Runway] {
        (airport.iata.flatMap { runways[$0] } ?? []).sorted { ($0.length ?? 0) > ($1.length ?? 0) }
    }
}
