import MapKit
import PaperplaneCore
import SwiftUI
import WidgetKit

struct RouteEntry: TimelineEntry {
    var date: Date
    var flight: GlanceFlight?
    /// Nil when the map couldn't be drawn, for example offline.
    var image: UIImage?
}

struct RouteProvider: TimelineProvider {
    func placeholder(in context: Context) -> RouteEntry { RouteEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (RouteEntry) -> Void) {
        load(size: context.displaySize, completion: completion)
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<RouteEntry>) -> Void) {
        load(size: context.displaySize) { entry in
            // The next time a different flight, or a different state of this one, should show.
            let change = [entry.flight?.departure, entry.flight?.arrival].compactMap { $0 }.first { $0 > entry.date }
            let refresh = change ?? entry.date.addingTimeInterval(3600)
            completion(Timeline(entries: [entry], policy: .after(refresh)))
        }
    }

    private func load(size: CGSize, completion: @escaping @Sendable (RouteEntry) -> Void) {
        let now = Date.now
        let flight = GlanceFlight.next(in: GlanceStore.load(), at: now)
        guard let flight, let from = flight.originLocation, let to = flight.destinationLocation else {
            completion(RouteEntry(date: now, flight: flight))
            return
        }
        let route = RouteRegion(from: from, to: to)
        let options = MKMapSnapshotter.Options()
        options.size = size
        options.region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: route.center.latitude, longitude: route.center.longitude),
            span: MKCoordinateSpan(latitudeDelta: route.latitudeSpan, longitudeDelta: route.longitudeSpan))
        MKMapSnapshotter(options: options).start { snapshot, _ in
            completion(RouteEntry(date: now, flight: flight, image: snapshot.map { draw(route, on: $0, size: size) }))
        }
    }

    private func draw(_ route: RouteRegion, on snapshot: MKMapSnapshotter.Snapshot, size: CGSize) -> UIImage {
        UIGraphicsImageRenderer(size: size).image { _ in
            snapshot.image.draw(at: .zero)
            let points = route.path.map { point in
                var longitude = point.longitude
                if longitude > 180 { longitude -= 360 }
                if longitude < -180 { longitude += 360 }
                return snapshot.point(for: CLLocationCoordinate2D(latitude: point.latitude, longitude: longitude))
            }
            let line = UIBezierPath()
            for (index, point) in points.enumerated() {
                // A jump of half the picture means the line left one side and came back on the other.
                if index == 0 || abs(point.x - points[index - 1].x) > size.width / 2 {
                    line.move(to: point)
                } else {
                    line.addLine(to: point)
                }
            }
            line.lineWidth = 3
            line.lineCapStyle = .round
            UIColor.systemBlue.setStroke()
            line.stroke()
            for end in [points.first, points.last].compactMap({ $0 }) {
                let dot = UIBezierPath(ovalIn: CGRect(x: end.x - 4, y: end.y - 4, width: 8, height: 8))
                UIColor.systemBlue.setFill()
                dot.fill()
            }
        }
    }
}

struct RouteMapWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "RouteMap", provider: RouteProvider()) { entry in
            RouteMapView(entry: entry)
                .widgetURL(URL(string: "paperplane://flights"))
        }
        .configurationDisplayName("Route Map")
        .description("Your next flight on a map.")
        .supportedFamilies([.systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

struct RouteMapView: View {
    let entry: RouteEntry

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            if let flight = entry.flight {
                VStack(alignment: .leading) {
                    Text("\(flight.number) \(flight.route)").font(.headline)
                    Text(
                        flight.departure > entry.date
                            ? "Departs \(flight.departureText)" : "Arrives \(flight.arrivalText)"
                    )
                    .font(.caption)
                }
                .padding(8)
                .background(.regularMaterial, in: .rect(cornerRadius: 10))
                .padding(10)
            } else {
                Label("No upcoming flights", systemImage: "airplane")
                    .font(.caption)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        .containerBackground(for: .widget) {
            if let image = entry.image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color(.secondarySystemBackground)
            }
        }
    }
}
