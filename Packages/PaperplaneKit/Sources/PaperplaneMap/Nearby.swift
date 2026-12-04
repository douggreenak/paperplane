import CoreLocation
import Observation
import PaperplaneCore
import PaperplaneUI
import SwiftUI

public struct NearbyAircraft: Identifiable, Sendable {
    public var state: AircraftState
    /// Meters.
    public var distance: Double
    public var bearing: Double

    public var id: ICAO24 { state.id }

    static func sorted(_ states: [AircraftState], from center: Coordinate, within radius: Double) -> [NearbyAircraft] {
        states
            .filter { !$0.onGround }
            .map {
                NearbyAircraft(
                    state: $0,
                    distance: center.distance(to: $0.coordinate),
                    bearing: center.bearing(to: $0.coordinate)
                )
            }
            .filter { $0.distance <= radius }
            .sorted { $0.distance < $1.distance }
    }
}

/// The user's position, requested only when the nearby list is opened.
@MainActor
@Observable
public final class UserLocation {
    public private(set) var coordinate: Coordinate?
    public private(set) var isDenied = false
    private let manager: CLLocationManager?

    public init() {
        manager = CLLocationManager()
    }

    /// A stand-in position for demo mode and tests, which never asks for permission.
    public init(fixed: Coordinate) {
        manager = nil
        coordinate = fixed
    }

    /// Waits for one position fix.
    func locate() async {
        guard let manager else { return }
        manager.requestWhenInUseAuthorization()
        do {
            for try await update in CLLocationUpdate.liveUpdates() {
                if update.authorizationDenied || update.authorizationDeniedGlobally {
                    isDenied = true
                    return
                }
                if let location = update.location {
                    isDenied = false
                    coordinate = Coordinate(
                        latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
                    return
                }
            }
        } catch {
            return
        }
    }
}

struct NearbyView: View {
    @Environment(\.dismiss) private var dismiss
    let model: LiveMapModel
    let location: UserLocation
    let units: UnitSystem

    @State private var results: [NearbyAircraft]?
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            List {
                if location.isDenied {
                    Text("Location access is off, so this lists aircraft around the middle of the map.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                if let failure {
                    Text(failure).foregroundStyle(.secondary)
                }
                ForEach(results ?? []) { item in
                    Button {
                        model.focus(on: item.state)
                        model.isFollowing = true
                        dismiss()
                    } label: {
                        AircraftRow(state: item.state, detail: detail(item))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("nearbyRow")
                }
            }
            .overlay {
                if results == nil && failure == nil {
                    ProgressView()
                } else if results?.isEmpty == true {
                    ContentUnavailableView("No Aircraft Nearby", systemImage: "airplane")
                }
            }
            .navigationTitle("Nearby")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await load() } }
                }
            }
            .task { await load() }
        }
        .sheetSizing()
    }

    private func load() async {
        await location.locate()
        do {
            results = try await model.nearby(to: location.coordinate ?? model.viewport.center)
            failure = nil
        } catch {
            failure = LiveMapModel.describe(error)
        }
    }

    private func detail(_ item: NearbyAircraft) -> String {
        let distance =
            switch units {
            case .aviation: "\(Int((item.distance / UnitConversion.metersPerNauticalMile).rounded())) nm"
            case .metric: "\(Int((item.distance / 1000).rounded())) km"
            case .imperial: "\(Int((item.distance / 1609.344).rounded())) mi"
            }
        let direction = SkyPosition.compass(item.bearing)
        let altitude = item.state.altitude.map { " · " + units.altitude(meters: $0) } ?? ""
        // Only meaningful from where the user is standing.
        let look =
            location.coordinate.flatMap { SkyPosition(of: item.state, from: $0) }
            .map { $0.elevation > 0 ? " · look \(Int($0.elevation.rounded()))° up" : " · below the horizon" } ?? ""
        return "\(distance) \(direction)\(altitude)\(look)"
    }
}

struct AircraftRow: View {
    let state: AircraftState
    let detail: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: Spacing.xSmall) {
                Text(state.callsign ?? state.id.value.uppercased()).font(Typography.value)
                Text([state.aircraft.registration, state.aircraft.typeCode].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(detail).font(.caption).foregroundStyle(.secondary)
        }
        .contentShape(.rect)
    }
}

extension View {
    /// Mac sheets have no intrinsic size for lists and forms.
    func sheetSizing() -> some View {
        #if os(macOS)
            frame(minWidth: 420, minHeight: 480)
        #else
            presentationDetents([.medium, .large])
        #endif
    }
}
