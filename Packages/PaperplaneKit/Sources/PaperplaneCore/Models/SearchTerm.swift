import Foundation

/// Interprets what someone typed into the search field.
public struct SearchTerm: Hashable, Sendable {
    public let text: String

    public init(_ raw: String) {
        text = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    /// An airline-style flight number with a two character IATA code, such as `AS65` or `B6 123`.
    public var iataFlight: (airline: String, number: String)? {
        guard let match = text.wholeMatch(of: /([A-Z][A-Z0-9]|[0-9][A-Z]) ?([0-9]{1,4})/) else { return nil }
        return (String(match.1), String(match.2))
    }

    /// The ICAO airline code leading a callsign such as `ASA65`. Nil for registrations used as callsigns.
    public static func airlineDesignator(inCallsign callsign: String) -> String? {
        callsign.uppercased().wholeMatch(of: /([A-Z]{3})[0-9][A-Z0-9]*/).map { String($0.1) }
    }

    private var compact: String { text.filter { !$0.isWhitespace } }

    /// Worldwide lookups worth trying, most likely first. Flight numbers still need their IATA code
    /// translated to a callsign by the caller.
    public var directQueries: [AircraftQuery] {
        let value = compact
        guard (2...8).contains(value.filter { $0 != "-" }.count),
            value.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
        else { return [] }
        if value.contains("-") { return [.registration(value)] }
        // ICAO callsign: three letters then a number.
        if value.wholeMatch(of: /[A-Z]{3}[0-9][A-Z0-9]{0,3}/) != nil { return [.callsign(value)] }
        // US registration.
        if value.wholeMatch(of: /N[1-9][0-9A-Z]{0,4}/) != nil { return [.registration(value), .callsign(value)] }
        // ICAO type designators are two to four characters with at least one digit, such as B77L.
        if value.count <= 4 && value.contains(where: \.isNumber) { return [.type(value), .callsign(value)] }
        return [.callsign(value), .registration(value)]
    }
}
