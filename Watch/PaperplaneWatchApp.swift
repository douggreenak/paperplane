import PaperplaneCore
import SwiftUI
import WatchConnectivity
import WatchKit
import WidgetKit

@main
struct PaperplaneWatchApp: App {
    @State private var model = WatchModel()

    var body: some Scene {
        WindowGroup {
            FlightList(model: model)
        }
    }
}

/// Flights as last sent by the phone, kept so they show without it nearby.
@MainActor
@Observable
final class WatchModel {
    private(set) var flights = GlanceStore.load()
    @ObservationIgnored private var receiver: PhoneReceiver?

    init() {
        receiver = PhoneReceiver { [weak self] data in
            Task { @MainActor in self?.receive(data) }
        }
    }

    private func receive(_ data: Data) {
        guard let flights = GlanceStore.flights(from: data) else { return }
        // A tap on the wrist when a flight already shown moves, changes gate or is cancelled.
        if !GlanceFlight.changes(from: self.flights, to: flights).isEmpty {
            WKInterfaceDevice.current().play(.notification)
        }
        self.flights = flights
        // The app group is how the complications read these.
        GlanceStore.save(flights)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

private final class PhoneReceiver: NSObject, WCSessionDelegate, Sendable {
    private let received: @Sendable (Data) -> Void

    init(received: @escaping @Sendable (Data) -> Void) {
        self.received = received
        super.init()
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?) {
        deliver(session.receivedApplicationContext)
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        deliver(context)
    }

    private func deliver(_ context: [String: Any]) {
        if let data = GlanceStore.data(in: context) { received(data) }
    }
}

struct FlightList: View {
    let model: WatchModel

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                let upcoming = model.flights.filter { $0.arrival > timeline.date }
                    .sorted { $0.departure < $1.departure }
                List(upcoming) { flight in
                    NavigationLink {
                        FlightPage(flight: flight)
                    } label: {
                        row(flight, now: timeline.date)
                    }
                }
                .overlay {
                    if upcoming.isEmpty {
                        ContentUnavailableView(
                            "No Flights", systemImage: "airplane",
                            description: Text("Add flights in Paperplane on your iPhone."))
                    }
                }
            }
            .navigationTitle("Flights")
        }
    }

    private func row(_ flight: GlanceFlight, now: Date) -> some View {
        VStack(alignment: .leading) {
            Text(flight.route).font(.headline)
            Text("\(flight.number) · \(flight.departureText)").font(.caption)
            if flight.isCancelled {
                Text("Cancelled").font(.caption2).foregroundStyle(.red)
            } else {
                if let delay = flight.delayText {
                    Text(delay).font(.caption2).foregroundStyle(.orange)
                }
                let departing = flight.departure > now
                Text(
                    "\(departing ? "Departs" : "Arrives") in \(departing ? flight.departure : flight.arrival, style: .relative)"
                )
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }
}

struct FlightPage: View {
    let flight: GlanceFlight

    var body: some View {
        List {
            TimelineView(.periodic(from: .now, by: 60)) { timeline in
                LabeledContent("Expected", value: flight.phase(at: timeline.date))
            }
            if let delay = flight.delayText {
                LabeledContent("Departure", value: delay)
            }
            LabeledContent("Departs", value: flight.departureText)
            LabeledContent("Arrives", value: flight.arrivalText)
            if let gate = flight.gate {
                LabeledContent("Gate", value: gate)
            }
            LabeledContent("Date", value: flight.departure.formatted(.dateTime.weekday().month().day()))
            Text("Times as entered on your iPhone.").font(.caption2).foregroundStyle(.secondary)
        }
        .navigationTitle(flight.number)
    }
}
