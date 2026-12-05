import Foundation
import PaperplaneCore

/// Compares each look at a followed flight with the one before, and says what is new.
enum FlightDiff {
    /// Meters.
    static let nearOrigin = 80_000.0
    static let atDestination = 10_000.0
    static let awayFromAirports = 30_000.0
    /// Only a departure seen this close to the origin says when it happened.
    static let timedDeparture = 40_000.0
    static let silence: TimeInterval = 600
    static let arrivalStep: TimeInterval = 15 * 60
    /// Time between leaving the gate and first being heard airborne.
    static let taxi: TimeInterval = 15 * 60

    /// Updates `watch` with what was received now. `state` is nil when nothing was.
    static func observe(
        _ watch: inout Watch, flight: Flight, state: AircraftState?, airports: AirportDatabase, now: Date
    ) -> (events: [ServerEvent], departureDelay: TimeInterval?) {
        var events: [ServerEvent] = []
        var departureDelay: TimeInterval?
        let id = watch.observation.flightID
        func event(_ kind: ServerEvent.Kind, _ title: String, _ detail: String) {
            events.append(ServerEvent(flightID: id, time: now, kind: kind, title: title, detail: detail))
        }
        let origin = flight.origin.airport
        let destination = flight.destination.airport
        let previous = watch.observation.aircraft
        let wasAirborne = previous.map { !$0.onGround } ?? false
        watch.checked = now
        watch.observation.checked = now
        guard watch.observation.landed == nil else { return ([], nil) }

        guard let state else {
            // Aircraft often go unheard low down. Silence there, beside the destination, means it landed.
            if wasAirborne, let previous, now.timeIntervalSince(previous.positionTime) >= silence,
                previous.coordinate.distance(to: destination.coordinate) < awayFromAirports,
                let altitude = previous.altitude, altitude - (destination.elevation ?? 0) < 900
            {
                watch.observation.landed = previous.positionTime
                watch.observation.landingIsAssumed = true
                event(
                    .landed, "\(flight.number) has probably landed",
                    "Its signal ended low near \(destination.code).")
            }
            return (events, nil)
        }
        watch.observation.aircraft = state

        if !state.onGround {
            let fromOrigin = state.coordinate.distance(to: origin.coordinate)
            if watch.observation.departed == nil, fromOrigin < nearOrigin {
                watch.observation.departed = state.positionTime
                event(.departed, "\(flight.number) has taken off", "Seen leaving \(origin.code).")
                // Joining a flight already climbing doesn't say when it took off.
                if fromOrigin < timedDeparture, previous != nil, let scheduled = flight.origin.times.scheduled {
                    departureDelay = max(0, state.positionTime.timeIntervalSince(scheduled) - taxi)
                }
            }
            let progress = FlightProgress(flight: flight, state: state, now: now)
            if progress.fraction > 0.2, let arrival = progress.estimatedArrival {
                watch.observation.estimatedArrival = arrival
                if let reference = watch.announcedArrival ?? flight.destination.times.scheduled,
                    abs(arrival.timeIntervalSince(reference)) >= arrivalStep
                {
                    watch.announcedArrival = arrival
                    let minutes = Int((abs(arrival.timeIntervalSince(reference)) / 60).rounded())
                    let direction = arrival > reference ? "later" : "earlier"
                    event(
                        .arrivalChanged, "\(flight.number) arrival moved",
                        "Now estimated about \(minutes) minutes \(direction), from its position and speed.")
                }
            }
        } else if wasAirborne {
            watch.observation.landed = state.positionTime
            if state.coordinate.distance(to: destination.coordinate) < atDestination {
                event(.landed, "\(flight.number) has landed", "On the ground at \(destination.code).")
            } else if state.coordinate.distance(to: destination.coordinate) > awayFromAirports {
                watch.observation.divertedTo = state.coordinate
                if state.coordinate.distance(to: origin.coordinate) < awayFromAirports {
                    event(.diverted, "\(flight.number) returned", "It landed back near \(origin.code).")
                } else {
                    let near = airports.nearest(to: state.coordinate).map { " near \($0.code)" } ?? ""
                    event(.diverted, "\(flight.number) diverted", "It landed\(near), not at \(destination.code).")
                }
            } else {
                event(.landed, "\(flight.number) has landed", "On the ground near \(destination.code).")
            }
        }
        return (events, departureDelay)
    }
}
