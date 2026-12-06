import MapKit
import PaperplaneCore
import SwiftUI

extension EnvironmentValues {
    /// The user's own server, when one is set up.
    @Entry public var serverClient: ServerClient?
}

private func location(_ coordinate: Coordinate) -> CLLocationCoordinate2D {
    CLLocationCoordinate2D(latitude: coordinate.latitude, longitude: coordinate.longitude)
}

/// A slider through a list of moments, with a button that plays them in order.
struct PlaybackBar: View {
    let times: [Date]
    @Binding var index: Int
    @State private var isPlaying = false

    var body: some View {
        VStack(spacing: Spacing.small) {
            if times.indices.contains(index) {
                Text(times[index], format: .dateTime.weekday().month().day().hour().minute())
                    .font(Typography.value)
            }
            HStack(spacing: Spacing.medium) {
                Button(isPlaying ? "Pause" : "Play", systemImage: isPlaying ? "pause.fill" : "play.fill") {
                    if !isPlaying && index >= times.count - 1 { index = 0 }
                    isPlaying.toggle()
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.glass)
                if times.count > 1 {
                    Slider(
                        value: Binding(get: { Double(index) }, set: { index = Int($0.rounded()) }),
                        in: 0...Double(times.count - 1)
                    )
                    .accessibilityLabel("Time")
                    .accessibilityValue(
                        times.indices.contains(index)
                            ? times[index].formatted(.dateTime.weekday().month().day().hour().minute()) : "")
                }
            }
        }
        .padding(Spacing.medium)
        .glassSurface(in: .rect(cornerRadius: CornerRadius.card))
        .padding(Spacing.medium)
        .task(id: isPlaying) {
            while isPlaying && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                if index < times.count - 1 { index += 1 } else { isPlaying = false }
            }
        }
    }
}

/// The path of one followed flight as the server recorded it.
public struct TrackPlaybackView: View {
    @Environment(\.serverClient) private var server
    private let flight: UUID
    private let title: String
    @State private var points: [TrackPoint] = []
    @State private var index = 0
    @State private var problem: String?
    @State private var isLoading = true

    public init(flight: UUID, title: String) {
        self.flight = flight
        self.title = title
    }

    public var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else if points.isEmpty {
                ContentUnavailableView(
                    "Nothing Recorded", systemImage: "point.topleft.down.to.point.bottomright.curvepath",
                    description: Text(problem ?? "The server records a flight's path while it is in the air."))
            } else {
                Map {
                    MapPolyline(coordinates: points.map { location($0.coordinate) })
                        .stroke(Palette.accent.opacity(0.35), lineWidth: 2)
                    MapPolyline(coordinates: points.prefix(index + 1).map { location($0.coordinate) })
                        .stroke(Palette.accent, lineWidth: 4)
                    if points.indices.contains(index) {
                        Marker(title, systemImage: "airplane", coordinate: location(points[index].coordinate))
                    }
                }
                .safeAreaInset(edge: .bottom) { PlaybackBar(times: points.map(\.time), index: $index) }
            }
        }
        .navigationTitle(title)
        .task {
            do {
                points = try await server?.track(flight: flight).points ?? []
                index = max(0, points.count - 1)
            } catch {
                problem = "The server didn't answer."
            }
            isLoading = false
        }
    }
}

/// Traffic the server recorded around a place, to scrub back through.
public struct TrafficPlaybackView: View {
    @Environment(\.serverClient) private var server
    private let region: BoundingBox
    @State private var hours = 1
    @State private var frames: [HistoryFrame] = []
    @State private var index = 0
    @State private var message: String?
    @State private var isLoading = true

    public init(region: BoundingBox) {
        self.region = region
    }

    private var start: MapCameraPosition {
        .region(
            MKCoordinateRegion(
                center: location(region.center),
                span: MKCoordinateSpan(
                    latitudeDelta: min(region.latitudeSpan, 120), longitudeDelta: min(region.longitudeSpan, 180))))
    }

    public var body: some View {
        Map(initialPosition: start) {
            if frames.indices.contains(index) {
                ForEach(frames[index].aircraft.prefix(400)) { aircraft in
                    Annotation(aircraft.callsign ?? aircraft.icao24, coordinate: location(aircraft.coordinate)) {
                        Image(systemName: "airplane")
                            .rotationEffect(.degrees((aircraft.track ?? 90) - 90))
                            .foregroundStyle(aircraft.onGround ? .secondary : Palette.accent)
                    }
                    .annotationTitles(.hidden)
                }
            }
        }
        .overlay {
            if isLoading {
                ProgressView()
            } else if let message {
                Text(message)
                    .multilineTextAlignment(.center)
                    .padding(Spacing.medium)
                    .glassSurface(in: .rect(cornerRadius: CornerRadius.card))
                    .padding(Spacing.medium)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !frames.isEmpty { PlaybackBar(times: frames.map(\.time), index: $index).id(hours) }
        }
        .safeAreaInset(edge: .top) {
            Picker("How far back", selection: $hours) {
                Text("1 hour").tag(1)
                Text("6 hours").tag(6)
                Text("24 hours").tag(24)
                Text("48 hours").tag(48)
            }
            .pickerStyle(.segmented)
            .padding(Spacing.small)
            .glassSurface(in: .capsule)
            .padding(.horizontal, Spacing.medium)
        }
        .navigationTitle("Past Traffic")
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
        .task(id: hours) { await load() }
    }

    private func load() async {
        guard let server else { return }
        isLoading = true
        message = nil
        do {
            let now = Date.now
            let page = try await server.traffic(
                from: now.addingTimeInterval(TimeInterval(-hours) * 3600), to: now, in: region)
            guard !Task.isCancelled else { return }
            frames = page.frames
            index = 0
            if frames.isEmpty {
                let records = try await server.status().recordsTraffic
                message =
                    records
                    ? "Nothing was recorded in this time."
                    : "Your server isn't recording an area. Set PAPERPLANE_RECORD on it."
            } else if frames.allSatisfy(\.aircraft.isEmpty) {
                message = "Nothing was recorded here. Look where your server records."
            }
        } catch {
            guard !Task.isCancelled else { return }
            frames = []
            message = "The server didn't answer."
        }
        isLoading = false
    }
}
