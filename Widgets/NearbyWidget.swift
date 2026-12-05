import CoreLocation
import PaperplaneCore
import SwiftUI
import WidgetKit

struct NearbyEntry: TimelineEntry {
    enum Content {
        case aircraft([NearbyGlance])
        /// Nowhere to look around yet.
        case noPlace
        case unavailable
    }

    var date: Date
    var content: Content
}

struct NearbyProvider: TimelineProvider {
    /// About 48 requests a day, well inside the feed's daily allowance.
    private static let refresh: TimeInterval = 1800

    func placeholder(in context: Context) -> NearbyEntry { NearbyEntry(date: .now, content: .aircraft([])) }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (NearbyEntry) -> Void) {
        load(completion)
    }

    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<NearbyEntry>) -> Void) {
        load { entry in
            completion(Timeline(entries: [entry], policy: .after(entry.date.addingTimeInterval(Self.refresh))))
        }
    }

    private func load(_ completion: @escaping @Sendable (NearbyEntry) -> Void) {
        guard let center = place() else {
            completion(NearbyEntry(date: .now, content: .noPlace))
            return
        }
        Task {
            do {
                let snapshot = try await ReadsbProvider.adsbLol().snapshot(in: NearbyGlance.region(around: center))
                let nearby = NearbyGlance.closest(in: snapshot.aircraft, to: center, limit: 8)
                completion(NearbyEntry(date: .now, content: .aircraft(nearby)))
            } catch {
                completion(NearbyEntry(date: .now, content: .unavailable))
            }
        }
    }

    /// The device's last known position if widgets may use it, otherwise the one the app last found.
    private func place() -> Coordinate? {
        let manager = CLLocationManager()
        if manager.isAuthorizedForWidgetUpdates, let location = manager.location {
            return Coordinate(latitude: location.coordinate.latitude, longitude: location.coordinate.longitude)
        }
        return NearbyPlace.load()
    }
}

struct NearbyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Nearby", provider: NearbyProvider()) { entry in
            NearbyWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "paperplane://map"))
        }
        .configurationDisplayName("Nearby Aircraft")
        .description("The aircraft closest to you.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}

struct NearbyWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NearbyEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if family != .accessoryRectangular {
                HStack {
                    Label("Nearby", systemImage: "location").font(.caption.bold())
                    Spacer()
                    // The list is only as fresh as the last refresh, so say when that was.
                    Text(entry.date, style: .time).font(.caption2).foregroundStyle(.secondary)
                }
            }
            switch entry.content {
            case .noPlace: message("Open Paperplane and tap Nearby to choose where to look.")
            case .unavailable: message("The live feed couldn't be reached.")
            case .aircraft(let aircraft):
                if aircraft.isEmpty {
                    message("No aircraft nearby.")
                } else {
                    ForEach(aircraft.prefix(rows)) { row($0) }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var rows: Int {
        switch family {
        case .systemLarge: 8
        case .accessoryRectangular: 3
        default: 5
        }
    }

    private func message(_ text: LocalizedStringKey) -> some View {
        Text(text).font(.caption).foregroundStyle(.secondary)
    }

    private func row(_ aircraft: NearbyGlance) -> some View {
        let units = NearbyPlace.units()
        let distance = "\(units.distance(meters: aircraft.distance)) \(SkyPosition.compass(aircraft.bearing))"
        return HStack {
            Text(aircraft.name).font(.caption.bold().monospaced()).lineLimit(1)
            if family == .systemMedium || family == .systemLarge {
                Text(aircraft.type ?? "").font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Text(aircraft.altitude.map { units.altitude(meters: $0) } ?? "").font(.caption2)
            } else {
                Spacer()
            }
            Text(distance).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
    }
}
