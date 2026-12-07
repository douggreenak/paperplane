import Charts
import PaperplaneCore
import PaperplaneUI
import SwiftUI

struct AircraftDetailCard: View {
    @Bindable var model: LiveMapModel
    let state: AircraftState
    let units: UnitSystem
    @State private var showsGraph = false
    @State private var showsAbout = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GlassCard {
            VStack(alignment: .leading, spacing: Spacing.medium) {
                // A swipe up, or a tap, opens everything else known about the flight.
                Capsule()
                    .fill(.secondary.opacity(0.5))
                    .frame(width: 36, height: 5)
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                    .onTapGesture { showsAbout = true }
                    .accessibilityHidden(true)
                header
                if typeSize.isAccessibilitySize {
                    // Large text doesn't fit above the tab bar, and some of the map should stay in view.
                    ScrollView { details }
                        .frame(height: 270)
                } else {
                    details
                }
            }
        }
        .frame(maxWidth: 440)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("aircraftCard")
        .accessibilityAction(named: "More details") { showsAbout = true }
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { drag in
                if drag.translation.height < -40, abs(drag.translation.width) < abs(drag.translation.height) {
                    showsAbout = true
                }
            }
        )
        .sheet(isPresented: $showsAbout) {
            AircraftAboutView(model: model, state: state, units: units)
                .presentationDetents([.medium, .large])
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            if let emergency = state.emergency {
                Label(emergency.title, systemImage: "exclamationmark.octagon.fill")
                    .font(.callout.bold())
                    .foregroundStyle(Palette.disrupted)
            }
            if let route = model.route {
                routeRow(route)
            }
            MetricGrid(columns: 3) {
                Metric(
                    "Altitude",
                    value: state.onGround ? "Ground" : state.altitude.map { units.altitude(meters: $0) })
                Metric("Speed", value: state.groundSpeed.map { units.speed(metersPerSecond: $0) })
                Metric("Heading", value: state.track.map { "\(Int($0.rounded()) % 360)°" })
                Metric("Vertical rate", value: state.verticalRate.map { units.verticalRate(metersPerSecond: $0) })
                Metric("Squawk", value: state.squawk)
                Metric("ICAO 24", value: state.id.value.uppercased())
            }
            if showsGraph, let trail = model.selectedTrail {
                TrailGraph(trail: trail, units: units)
            }
            stacking {
                Toggle("Follow", systemImage: "location.north.line", isOn: $model.isFollowing)
                Toggle("Graph", systemImage: "chart.xyaxis.line", isOn: $showsGraph)
                    .disabled((model.selectedTrail?.points.count ?? 0) < 2)
                if !typeSize.isAccessibilitySize { Spacer() }
                VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing) {
                    Text(state.source.rawValue)
                    Text("Seen \(state.positionTime, style: .relative) ago")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .toggleStyle(.button)
            .buttonStyle(.glass)
            .font(.caption)
        }
    }

    /// Side by side, or one above another at accessibility text sizes.
    private var stacking: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Spacing.small)) : AnyLayout(HStackLayout())
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading) {
                Text(state.callsign ?? state.id.value.uppercased())
                    .font(Typography.flightNumber)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("About this aircraft", systemImage: "info") { showsAbout = true }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            Button("Close", systemImage: "xmark") { model.selection = nil }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
        }
    }

    private func routeRow(_ route: FlightRoute) -> some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            stacking {
                HStack {
                    Text(code(route.origin)).font(Typography.flightNumber)
                    Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        .accessibilityLabel("to")
                    Text(code(route.destination)).font(Typography.flightNumber)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                if !typeSize.isAccessibilitySize { Spacer() }
                if let number = route.flightNumber {
                    Text(number).font(Typography.value)
                }
            }
            Text("\(route.origin.city ?? route.origin.name) to \(route.destination.city ?? route.destination.name)")
                .font(.caption)
            progressBar(route)
            // Routes are looked up by callsign, so they can be out of date.
            Text(["Usual route for this callsign", route.airline?.name].compactMap { $0 }.joined(separator: " · "))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    /// How far along the route the aircraft is, by its distance from either end.
    @ViewBuilder
    private func progressBar(_ route: FlightRoute) -> some View {
        let fit = route.fit(of: state.coordinate)
        let flown = max(0, min(fit.along, fit.total))
        FlightProgressBar(
            origin: code(route.origin), destination: code(route.destination),
            fraction: fit.total > 0 ? flown / fit.total : 0,
            flown: units.distance(meters: flown), remaining: units.distance(meters: fit.total - flown))
    }

    private func code(_ airport: Airport) -> String {
        airport.iata ?? airport.icao ?? "—"
    }

    private var subtitle: String {
        let military = state.aircraft.isMilitary == true ? "Military" : nil
        let parts = [state.aircraft.registration, state.aircraft.typeCode, state.originCountry, military]
            .compactMap { $0 }
        return parts.isEmpty ? "No registration data" : parts.joined(separator: " · ")
    }
}

/// Altitude over time, and speed where the feed history has it.
struct TrailGraph: View {
    let trail: Track
    let units: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.small) {
            chart("Altitude (\(units == .metric ? "m" : "ft"))", color: Palette.accent) { point in
                point.altitude.map { units == .metric ? $0 : $0 / UnitConversion.metersPerFoot }
            }
            chart("Speed (\(speedName))", color: Palette.delayed) { point in
                point.groundSpeed.map { speed in
                    switch units {
                    case .aviation: speed / UnitConversion.metersPerSecondPerKnot
                    case .metric: speed * 3.6
                    case .imperial: speed / 0.44704
                    }
                }
            }
        }
    }

    private var speedName: String {
        switch units {
        case .aviation: "kt"
        case .metric: "km/h"
        case .imperial: "mph"
        }
    }

    @ViewBuilder
    private func chart(_ title: String, color: Color, value: (TrackPoint) -> Double?) -> some View {
        let samples = trail.points.compactMap { point in value(point).map { (time: point.time, value: $0) } }
        if samples.count >= 2 {
            VStack(alignment: .leading) {
                Text(title).font(Typography.label).foregroundStyle(.secondary)
                Chart(samples, id: \.time) { sample in
                    LineMark(x: .value("Time", sample.time), y: .value(title, sample.value))
                        .foregroundStyle(color)
                }
                .frame(height: 70)
            }
        }
    }
}
