#if os(macOS)
    import PaperplaneCore
    import PaperplaneMap
    import PaperplaneTrips
    import SwiftData
    import SwiftUI

    /// The next flight in the menu bar.
    struct MenuBarContent: View {
        @Environment(\.openWindow) private var openWindow
        @Query private var records: [FollowedFlight]

        var body: some View {
            let flights = records.compactMap { (try? $0.flight()).flatMap(GlanceFlight.init) }
            if let flight = GlanceFlight.next(in: flights, at: .now) {
                Text("\(flight.number)  \(flight.route)")
                Text("Departs \(flight.departure.formatted(.dateTime.month().day())) at \(flight.departureText)")
                Text("Arrives \(flight.arrivalText)")
            } else {
                Text("No upcoming flights")
            }
            Divider()
            Button("Open Paperplane") { show(.flights) }
            Button("Add Flight…") {
                show(.flights)
                AppRouter.shared.addFlight(number: "")
            }
            Divider()
            Button("Quit Paperplane") { NSApplication.shared.terminate(nil) }
        }

        private func show(_ tab: AppTab) {
            AppRouter.shared.tab = tab
            openWindow(id: LiveMapView.mainWindowID)
            NSApplication.shared.activate()
        }
    }
#endif
