import Foundation

/// Finds a flight in free text such as a calendar event. It prefers missing a flight to inventing one:
/// both a flight number and two known airport codes are required.
public enum FlightDetector {
    public static func detect(in text: String, airports: AirportDatabase) -> (
        number: String, origin: String, destination: String
    )? {
        guard let route = route(in: text, airports: airports) else { return nil }
        for match in text.matches(of: /\b([A-Z][A-Z0-9]|[0-9][A-Z]) ?([0-9]{1,4})\b/) {
            return (String(match.1) + String(match.2), route.0, route.1)
        }
        return nil
    }

    private static func route(in text: String, airports: AirportDatabase) -> (String, String)? {
        func known(_ code: Substring) -> Bool { airports.airport(code: String(code)) != nil }
        // "ANC-SEA", "ANC → SEA", "ANC to SEA".
        for match in text.matches(of: /\b([A-Z]{3}) ?(?:-|–|—|→|>|\/| to | TO ) ?([A-Z]{3})\b/) {
            if known(match.1), known(match.2), match.1 != match.2 { return (String(match.1), String(match.2)) }
        }
        // "Anchorage (ANC) to Seattle (SEA)".
        let bracketed = text.matches(of: /\(([A-Z]{3})\)/).map(\.1).filter(known)
        if bracketed.count >= 2, bracketed[0] != bracketed[1] { return (String(bracketed[0]), String(bracketed[1])) }
        return nil
    }
}
