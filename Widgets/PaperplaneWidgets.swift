import ActivityKit
import PaperplaneCore
import SwiftUI
import WidgetKit

@main
struct PaperplaneWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextFlightWidget()
        UpcomingFlightsWidget()
        RouteMapWidget()
        NearbyWidget()
        FlightLiveActivity()
    }
}

struct FlightEntry: TimelineEntry {
    var date: Date
    var flights: [GlanceFlight]
}

struct FlightProvider: TimelineProvider {
    func placeholder(in context: Context) -> FlightEntry { FlightEntry(date: .now, flights: []) }

    func getSnapshot(in context: Context, completion: @escaping (FlightEntry) -> Void) {
        completion(entry(at: .now, from: GlanceStore.load()))
    }

    /// Refreshes whenever a flight departs or lands, which is when what's shown changes.
    func getTimeline(in context: Context, completion: @escaping (Timeline<FlightEntry>) -> Void) {
        let flights = GlanceStore.load()
        let now = Date.now
        let changes = flights.flatMap { [$0.departure, $0.arrival] }.filter { $0 > now }.sorted().prefix(20)
        completion(Timeline(entries: ([now] + changes).map { entry(at: $0, from: flights) }, policy: .atEnd))
    }

    private func entry(at date: Date, from flights: [GlanceFlight]) -> FlightEntry {
        FlightEntry(
            date: date,
            flights: flights.filter { !$0.isCancelled && $0.arrival > date }.sorted { $0.departure < $1.departure })
    }
}

struct NextFlightWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextFlight", provider: FlightProvider()) { entry in
            NextFlightView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
                .widgetURL(URL(string: "paperplane://flights"))
        }
        .configurationDisplayName("Next Flight")
        .description("Your next flight and when it leaves.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct NextFlightView: View {
    @Environment(\.widgetFamily) private var family
    let entry: FlightEntry

    var body: some View {
        if let flight = entry.flights.first {
            let departed = flight.departure <= entry.date
            switch family {
            case .accessoryInline:
                Text("\(flight.number) \(departed ? "lands " + flight.arrivalText : flight.departureText)")
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text("\(flight.number) \(flight.route)").font(.headline)
                    countdown(flight, departed: departed)
                }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text(flight.number).font(.caption).foregroundStyle(.secondary)
                    Text(flight.route).font(.title3.bold()).minimumScaleFactor(0.7)
                    countdown(flight, departed: departed).font(.callout)
                    Spacer(minLength: 0)
                    Text(departed ? "Arrives \(flight.arrivalText)" : "Departs \(flight.departureText)")
                        .font(.caption)
                    if let gate = flight.gate, !departed {
                        Text("Gate \(gate)").font(.caption.bold())
                    }
                    if let delay = flight.delayText, !departed {
                        Text(delay).font(.caption2).foregroundStyle(.orange)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            Label("No upcoming flights", systemImage: "airplane").font(.caption)
        }
    }

    private func countdown(_ flight: GlanceFlight, departed: Bool) -> Text {
        Text(departed ? flight.arrival : flight.departure, style: .relative)
    }
}

struct UpcomingFlightsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "UpcomingFlights", provider: FlightProvider()) { entry in
            VStack(alignment: .leading, spacing: 8) {
                Label("Upcoming", systemImage: "airplane.departure").font(.caption.bold())
                if entry.flights.isEmpty {
                    Text("No upcoming flights").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(entry.flights.prefix(4)) { flight in
                    HStack {
                        Text(flight.route).font(.callout.bold())
                        Spacer()
                        Text(flight.departure, format: .dateTime.month().day())
                        Text(flight.departureText)
                    }
                    .font(.caption)
                }
                Spacer(minLength: 0)
            }
            .containerBackground(.fill.tertiary, for: .widget)
            .widgetURL(URL(string: "paperplane://flights"))
        }
        .configurationDisplayName("Upcoming Flights")
        .description("Your next few flights.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct FlightLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FlightActivityAttributes.self) { context in
            let flight = context.state.flight
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(flight.number).font(.headline)
                    Spacer()
                    if let gate = flight.gate { Text("Gate \(gate)").font(.subheadline.bold()) }
                }
                HStack {
                    endpoint(flight.origin, flight.departureText, .leading)
                    FlightBar(flight: flight)
                    endpoint(flight.destination, flight.arrivalText, .trailing)
                }
                Text("Based on the times you entered").font(.caption2).foregroundStyle(.secondary)
            }
            .padding()
            .widgetURL(URL(string: "paperplane://flights"))
        } dynamicIsland: { context in
            let flight = context.state.flight
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { endpoint(flight.origin, flight.departureText, .leading) }
                DynamicIslandExpandedRegion(.trailing) { endpoint(flight.destination, flight.arrivalText, .trailing) }
                DynamicIslandExpandedRegion(.center) { Text(flight.number).font(.headline) }
                DynamicIslandExpandedRegion(.bottom) { FlightBar(flight: flight) }
            } compactLeading: {
                Label(flight.destination, systemImage: "airplane").font(.caption.bold())
            } compactTrailing: {
                Text(timerInterval: Date.now...max(Date.now, flight.arrival), countsDown: true)
                    .monospacedDigit()
                    .frame(width: 56)
            } minimal: {
                Image(systemName: "airplane")
            }
        }
    }

    private func endpoint(_ code: String, _ time: String, _ alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment) {
            Text(code).font(.title2.bold())
            Text(time).font(.caption)
        }
    }
}

/// Fills from departure to arrival without needing updates.
private struct FlightBar: View {
    let flight: GlanceFlight

    var body: some View {
        ProgressView(
            timerInterval: flight.departure...max(flight.departure, flight.arrival), countsDown: false,
            label: { EmptyView() }, currentValueLabel: { EmptyView() })
    }
}
