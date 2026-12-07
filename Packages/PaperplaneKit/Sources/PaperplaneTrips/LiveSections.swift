import MapKit
import PaperplaneCore
import PaperplaneUI
import SwiftUI

/// How often an open flight asks the feeds again. Each check spends from the daily allowance.
private let refreshInterval: Duration = .seconds(60)

/// The flight in the air: map, progress and readings.
struct LiveFlightSection: View {
    @Environment(\.scenePhase) private var scenePhase
    let flight: Flight
    let tracker: FlightTracker
    let units: UnitSystem
    /// Called with each position, so the page can show the airframe.
    var onAircraft: (AircraftState) -> Void = { _ in }

    @State private var state: AircraftState?
    @State private var message: String?
    @State private var hasLoaded = false

    var body: some View {
        Section("Live") {
            // One row, because a task on the Section itself would be repeated for every row.
            VStack(alignment: .leading, spacing: Spacing.small) {
                content
            }
            .task(id: PollKey(flight: flight, active: scenePhase != .background)) {
                guard scenePhase != .background else { return }
                while !Task.isCancelled {
                    await refresh()
                    try? await Task.sleep(for: refreshInterval)
                }
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let state {
            live(state)
        } else if hasLoaded {
            Text(message ?? "This flight isn't being received right now.")
                .foregroundStyle(.secondary)
        } else {
            ProgressView()
        }
        if state != nil, let message {
            Text(message).font(.caption).foregroundStyle(.secondary)
        }
    }

    private struct PollKey: Equatable {
        var flight: Flight
        var active: Bool
    }

    private func refresh() async {
        do {
            let found = try await tracker.aircraft(for: flight)
            guard !Task.isCancelled else { return }
            state = found
            if let found { onAircraft(found) }
            message = nil
        } catch {
            guard !Task.isCancelled else { return }
            // Keep showing the last position.
            message = "The flight feeds didn't answer. Trying again shortly."
        }
        hasLoaded = true
    }

    @ViewBuilder
    private func live(_ state: AircraftState) -> some View {
        let progress = FlightProgress(flight: flight, state: state, now: .now)
        VStack(alignment: .leading, spacing: Spacing.small) {
            MetricGrid(columns: 3) {
                Metric("To go", value: FlightFormat.distance(progress.remaining, units: units))
                Metric(
                    "Time left",
                    value: progress.estimatedArrival.map { FlightFormat.duration($0.timeIntervalSinceNow) })
                Metric(
                    "Rough arrival",
                    value: progress.estimatedArrival.map { FlightFormat.time($0, at: flight.destination.airport) })
                Metric(
                    "Altitude",
                    value: state.onGround ? "Ground" : state.altitude.map { units.altitude(meters: $0) })
                Metric("Speed", value: state.groundSpeed.map { units.speed(metersPerSecond: $0) })
                if let zone = flight.destination.airport.timeZone {
                    Metric("Time at \(flight.destination.airport.code)", value: localTime(in: zone))
                }
            }
            Text("\(state.callsign ?? state.id.value) · position \(state.positionTime, style: .relative) ago")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        RouteMap(flight: flight, state: state)
            .frame(height: 220)
            .clipShape(.rect(cornerRadius: CornerRadius.control))
    }
}

private func localTime(in zone: TimeZone) -> String {
    var style = Date.FormatStyle.dateTime.hour().minute().timeZone()
    style.timeZone = zone
    return Date.now.formatted(style)
}

struct RouteMap: View {
    let flight: Flight
    let state: AircraftState

    var body: some View {
        let origin = location(flight.origin.airport.coordinate)
        let destination = location(flight.destination.airport.coordinate)
        let aircraft = location(state.coordinate)
        Map {
            MapPolyline(coordinates: [origin, aircraft], contourStyle: .geodesic)
                .stroke(Palette.accent, lineWidth: 3)
            MapPolyline(coordinates: [aircraft, destination], contourStyle: .geodesic)
                .stroke(Palette.accent, style: StrokeStyle(lineWidth: 2, dash: [6, 6]))
            Marker(flight.origin.airport.code, systemImage: "airplane.departure", coordinate: origin)
            Marker(flight.destination.airport.code, systemImage: "airplane.arrival", coordinate: destination)
            Annotation(state.callsign ?? "", coordinate: aircraft) {
                Image(systemName: "airplane")
                    .font(.title2)
                    .foregroundStyle(Palette.aircraftSelected)
                    // The symbol points east.
                    .rotationEffect(.degrees((state.track ?? 90) - 90))
            }
        }
    }

    private func location(_ c: Coordinate) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: c.latitude, longitude: c.longitude)
    }
}

/// Where the assigned aircraft is before departure.
struct InboundSection: View {
    let flight: Flight
    let tracker: FlightTracker
    let units: UnitSystem

    @State private var status: InboundStatus?
    @State private var failed = false

    var body: some View {
        Section("Where's My Plane") {
            VStack(alignment: .leading, spacing: Spacing.small) {
                if let status {
                    description(status)
                } else if failed {
                    Text("The flight feeds didn't answer.").foregroundStyle(.secondary)
                } else {
                    ProgressView()
                }
            }
            .task(id: flight) { await check() }
            // Checked on request, since the answer changes slowly and requests are limited.
            Button("Check again") { Task { await check() } }
        }
    }

    private func check() async {
        do {
            status = try await tracker.inbound(for: flight, now: .now)
            failed = false
        } catch {
            failed = true
        }
    }

    @ViewBuilder
    private func description(_ status: InboundStatus) -> some View {
        let tail = flight.registration ?? ""
        let origin = flight.origin.airport
        switch status {
        case .atOrigin:
            Label("\(tail) is on the ground at \(origin.code).", systemImage: "checkmark.circle")
        case .inbound(_, let from, let distance, let arrival):
            Label(
                "\(tail) is flying in from \(from.code), \(FlightFormat.distance(distance, units: units)) out.",
                systemImage: "airplane.arrival")
            if let arrival {
                LabeledContent("Rough arrival", value: FlightFormat.time(arrival, at: origin))
                if let departure = flight.departureTime, arrival > departure.addingTimeInterval(-Flight.boardingLead) {
                    Text("That's close to or after boarding time, so a delay is possible.")
                        .foregroundStyle(Palette.delayed)
                }
            }
        case .elsewhere(let state, let distance):
            Label(
                "\(tail) is \(state.onGround ? "on the ground" : "airborne") "
                    + "\(FlightFormat.distance(distance, units: units)) from \(origin.code).",
                systemImage: "location")
        case .notSeen:
            Text("\(tail) isn't being received right now.").foregroundStyle(.secondary)
        }
    }
}
