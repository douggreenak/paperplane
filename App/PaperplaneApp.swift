import PaperplaneAirports
import PaperplaneCore
import PaperplaneMap
import PaperplaneTrips
import PaperplaneUI
import SwiftData
import SwiftUI

@main
struct PaperplaneApp: App {
    /// Shared with App Intents, which can run without a window.
    static let sharedContainer: ModelContainer = {
        do {
            return try FlightStore.makeContainer()
        } catch {
            // Don't delete the user's data to recover; run without persistence instead.
            assertionFailure("Could not open the flight store: \(error)")
            return try! FlightStore.makeContainer(inMemory: true)
        }
    }()

    private let liveProvider: any FlightDataProvider = MergedProvider([ReadsbProvider.adsbLol(), OpenSkyProvider()])
    private let directory: any RouteDirectory = ADSBDBDirectory()
    private let airportInfo: any AirportInfoSource = PublicAirportInfo()
    @AppStorage("menuBar") private var showsMenuBar = true

    var body: some Scene {
        WindowGroup(id: "main") {
            RootView(liveProvider: liveProvider, directory: directory, airportInfo: airportInfo)
                .modifier(GlanceSync())
        }
        .modelContainer(Self.sharedContainer)
        .commands {
            CommandMenu("Go") {
                ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { index, tab in
                    Button(tab.title) { AppRouter.shared.tab = tab }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
                }
                Divider()
                Button("Add Flight…") { AppRouter.shared.addFlight(number: "") }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
            }
        }
        #if os(macOS)
            MenuBarExtra("Paperplane", systemImage: "airplane", isInserted: $showsMenuBar) {
                MenuBarContent().modelContainer(Self.sharedContainer)
            }
        #endif
    }
}

struct RootView: View {
    let liveProvider: any FlightDataProvider
    let directory: any RouteDirectory
    let airportInfo: any AirportInfoSource
    @AppStorage("units") private var units = UnitSystem.aviation
    @AppStorage("demoData") private var demoData = false

    var body: some View {
        @Bindable var router = AppRouter.shared
        TabView(selection: $router.tab) {
            Tab("Map", systemImage: "map", value: AppTab.map) {
                LiveMapView(model: makeMapModel(), location: makeLocation(), units: units)
                    // Rebuild the map when the data source changes.
                    .id(demoData)
            }
            Tab("My Flights", systemImage: "airplane.departure", value: AppTab.flights) {
                MyFlightsView(services: makeFlightServices(), units: units, newFlight: $router.pendingFlight)
                    .id(demoData)
            }
            Tab("Passport", systemImage: "globe", value: AppTab.passport) {
                PassportView(units: units)
            }
            Tab("Airports", systemImage: "building.2", value: AppTab.airports) {
                AirportsView(services: makeAirportServices(), units: units)
                    .id(demoData)
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Widgets and Live Activities link here.
        .onOpenURL { url in
            if url.scheme == "paperplane" { router.tab = .flights }
        }
    }

    /// Ted Stevens Anchorage International.
    private static let start = Coordinate(latitude: 61.17, longitude: -149.99)

    private func makeLocation() -> UserLocation {
        demoData ? UserLocation(fixed: Self.start) : UserLocation()
    }

    private func makeAirportServices() -> AirportServices {
        demoData
            ? AirportServices(info: MockAirportInfo(), traffic: MockProvider(center: Self.start))
            : AirportServices(info: airportInfo, traffic: liveProvider)
    }

    private func makeFlightServices() -> FlightServices {
        FlightServices(
            tracker: demoData
                ? FlightTracker(provider: MockProvider(center: Self.start), directory: MockRouteDirectory())
                : FlightTracker(provider: liveProvider, directory: directory),
            airportPages: makeAirportServices()
        )
    }

    private func makeMapModel() -> LiveMapModel {
        let start = Self.start
        return LiveMapModel(
            provider: demoData ? MockProvider(center: start) : liveProvider,
            region: BoundingBox(center: start, latitudeSpan: 4, longitudeSpan: 8),
            directory: demoData ? MockRouteDirectory() : directory,
            interval: demoData ? 5 : 20
        )
    }
}

struct SettingsView: View {
    @AppStorage("units") private var units = UnitSystem.aviation
    @AppStorage("demoData") private var demoData = false
    @AppStorage("menuBar") private var showsMenuBar = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink("Reminders") { ReminderSettings() }
                    #if os(macOS)
                        Toggle("Show next flight in the menu bar", isOn: $showsMenuBar)
                    #endif
                }
                Section("Display") {
                    Picker("Units", selection: $units) {
                        Text("Aviation").tag(UnitSystem.aviation)
                        Text("Metric").tag(UnitSystem.metric)
                        Text("Imperial").tag(UnitSystem.imperial)
                    }
                }
                Section {
                    Toggle("Demo traffic", isOn: $demoData)
                } header: {
                    Text("Data")
                } footer: {
                    Text("Shows simulated aircraft without using the free feeds' daily limits.")
                }
                Section("Sources") {
                    Link("adsb.lol (ODbL)", destination: URL(string: "https://adsb.lol")!)
                    Link("The OpenSky Network", destination: URL(string: "https://opensky-network.org")!)
                    Link("adsbdb (routes and airlines)", destination: URL(string: "https://www.adsbdb.com")!)
                    Link("OurAirports (airports)", destination: URL(string: "https://ourairports.com")!)
                    Link("Weather: aviationweather.gov", destination: URL(string: "https://aviationweather.gov")!)
                    Link("US airport status: FAA", destination: URL(string: "https://nasstatus.faa.gov")!)
                    Link("OpenFlights time zones (ODbL)", destination: URL(string: "https://openflights.org/data")!)
                }
                Section("Development") {
                    NavigationLink("Component gallery") { ComponentGallery() }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
        }
    }
}
