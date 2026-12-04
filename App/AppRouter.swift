import Observation

enum AppTab: String, CaseIterable {
    case map, flights, passport, airports, settings

    var title: String {
        switch self {
        case .map: "Map"
        case .flights: "My Flights"
        case .passport: "Passport"
        case .airports: "Airports"
        case .settings: "Settings"
        }
    }
}

/// Navigation requested from outside the view hierarchy: menus, shortcuts and widgets.
@MainActor
@Observable
final class AppRouter {
    static let shared = AppRouter()

    var tab = AppTab.map
    /// A flight number to start adding. Empty means a blank form.
    var pendingFlight: String?

    func addFlight(number: String) {
        tab = .flights
        pendingFlight = number
    }
}
