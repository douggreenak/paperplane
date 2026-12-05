import Foundation
import PaperplaneCore

/// A rule-of-thumb estimate of departure delay from what the free sources show. It knows nothing of crews, maintenance
/// or the airline's own plans, so a prediction of no delay means only that nothing here suggests one.
enum DelayPredictor {
    /// Time assumed between the incoming aircraft landing and leaving again.
    static let turnaround: TimeInterval = 40 * 60

    struct Inputs: Sendable {
        var inbound: InboundStatus = .notSeen
        var originNotices: [AirportNotice] = []
        var destinationNotices: [AirportNotice] = []
        var originWeather: FlightCategory?
        var pastDelays: [TimeInterval] = []
    }

    static func predict(_ flight: Flight, inputs: Inputs, now: Date) -> DelayPrediction? {
        guard let departure = flight.origin.times.scheduled ?? flight.departureTime, departure > now,
            departure.timeIntervalSince(now) <= 86_400
        else { return nil }
        var findings: [(delay: TimeInterval, reason: String, isDirect: Bool)] = []

        switch inputs.inbound {
        case .inbound(_, let from, _, let arrival?):
            let late = arrival.addingTimeInterval(turnaround).timeIntervalSince(departure)
            if late > 0 { findings.append((late, "The incoming aircraft is running late from \(from.code).", true)) }
        case .elsewhere(_, let distance):
            // Close to departure and still far away: allow for the flight over and a turnaround.
            let needed = distance / 220 + turnaround
            let late = needed - departure.timeIntervalSince(now)
            if departure.timeIntervalSince(now) < 3 * 3600 && distance > 100_000 && late > 0 {
                let miles = Int((distance / 1000).rounded())
                findings.append((late, "The assigned aircraft is still \(miles) km away.", true))
            }
        default:
            break
        }

        // Notices describe the present, so they say little about a departure many hours off.
        if departure.timeIntervalSince(now) < 6 * 3600 {
            for (notices, airport) in [
                (inputs.originNotices, flight.origin.airport),
                (inputs.destinationNotices, flight.destination.airport),
            ] {
                let isOrigin = airport.code == flight.origin.airport.code
                for notice in notices {
                    switch notice.kind {
                    case .groundStop:
                        findings.append((45 * 60, "Ground stop affecting \(airport.code).", true))
                    case .groundDelay, .delay:
                        // Arrival delays at the origin, or departure delays at the destination, aren't this flight's.
                        let wanted = isOrigin ? "Arrival" : "Departure"
                        let figures = notice.details.filter { !$0.label.hasPrefix(wanted) }.compactMap {
                            minutes($0.value)
                        }
                        guard isOrigin || notice.kind == .groundDelay, !figures.isEmpty else { continue }
                        let typical = figures.reduce(0, +) / Double(figures.count)
                        findings.append((typical * 60, "FAA reports delays at \(airport.code).", true))
                    case .closure, .other:
                        // Most closure notices apply only to some kinds of flying.
                        continue
                    }
                }
            }
            switch inputs.originWeather {
            case .lifr:
                findings.append((20 * 60, "Very low cloud or visibility at \(flight.origin.airport.code).", false))
            case .ifr: findings.append((10 * 60, "Low cloud or visibility at \(flight.origin.airport.code).", false))
            default: break
            }
        }

        if inputs.pastDelays.count >= 3 {
            let sorted = inputs.pastDelays.sorted()
            let median = sorted[sorted.count / 2]
            if median >= 10 * 60 {
                findings.append((median, "This flight number has often left late.", false))
            }
        }

        // Causes overlap, so the largest stands for them rather than their sum.
        let worst = findings.max { $0.delay < $1.delay }
        let delay = ((worst?.delay ?? 0) / 300).rounded() * 300
        return DelayPrediction(
            delay: delay,
            confidence: worst?.isDirect == true ? .medium : .low,
            reasons: delay > 0 ? findings.sorted { $0.delay > $1.delay }.map(\.reason) : [],
            madeAt: now)
    }

    /// Reads the FAA's durations, such as `45 minutes` or `1 hour and 5 minutes`.
    static func minutes(_ text: String) -> Double? {
        let lower = text.lowercased()
        let hours = lower.firstMatch(of: /([0-9]+) *hour/).flatMap { Double($0.1) }
        let rest = lower.firstMatch(of: /([0-9]+) *min/).flatMap { Double($0.1) }
        if hours == nil && rest == nil { return nil }
        return (hours ?? 0) * 60 + (rest ?? 0)
    }
}
