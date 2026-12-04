import PaperplaneCore
import SwiftUI
import WidgetKit

@main
struct PaperplaneWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        NextFlightComplication()
    }
}

struct ComplicationEntry: TimelineEntry {
    var date: Date
    var flight: GlanceFlight?
}

struct ComplicationProvider: TimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry { ComplicationEntry(date: .now) }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        completion(ComplicationEntry(date: .now, flight: GlanceFlight.next(in: GlanceStore.load(), at: .now)))
    }

    /// Changes whenever a flight departs or lands.
    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let flights = GlanceStore.load()
        let now = Date.now
        let changes = flights.flatMap { [$0.departure, $0.arrival] }.filter { $0 > now }.sorted().prefix(20)
        let entries = ([now] + changes).map { date in
            ComplicationEntry(date: date, flight: GlanceFlight.next(in: flights, at: date))
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

struct NextFlightComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextFlightComplication", provider: ComplicationProvider()) { entry in
            ComplicationView(entry: entry)
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Next Flight")
        .description("Your next flight and when it leaves.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ComplicationEntry

    var body: some View {
        if let flight = entry.flight {
            let departed = flight.departure <= entry.date
            let time = departed ? flight.arrivalText : flight.departureText
            switch family {
            case .accessoryInline:
                Text("\(flight.number) \(departed ? "lands " : "")\(time)")
            case .accessoryRectangular:
                VStack(alignment: .leading) {
                    Text("\(flight.number) \(flight.route)").font(.headline)
                    Text("\(departed ? "Lands" : "Departs") \(time)")
                    if let delay = flight.delayText { Text(delay) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            case .accessoryCorner:
                Image(systemName: departed ? "airplane.arrival" : "airplane.departure")
                    .font(.title2)
                    .widgetLabel("\(flight.number) \(time)")
            default:
                VStack(spacing: 0) {
                    Image(systemName: departed ? "airplane.arrival" : "airplane.departure").font(.caption)
                    Text(time).font(.caption2).minimumScaleFactor(0.6)
                }
            }
        } else {
            Image(systemName: "airplane").accessibilityLabel("No upcoming flights")
        }
    }
}
