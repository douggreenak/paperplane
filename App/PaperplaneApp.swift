import PaperplaneAirports
import PaperplaneCore
import PaperplaneMap
import PaperplaneTrips
import PaperplaneUI
import SwiftData
import SwiftUI
import UserNotifications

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
    private let mapLayers: any MapLayerSource = PublicMapLayers()
    @AppStorage("menuBar") private var showsMenuBar = true

    init() {
        UNUserNotificationCenter.current().delegate = NotificationPresenter.shared
    }

    var body: some Scene {
        WindowGroup(id: LiveMapView.mainWindowID) {
            RootView(publicFeeds: liveProvider, directory: directory, airportInfo: airportInfo, mapLayers: mapLayers)
                .modifier(GlanceSync())
                #if os(macOS)
                    // Narrower than this and the flight columns don't fit beside the sidebar.
                    .frame(minWidth: 1000, minHeight: 620)
                #endif
        }
        .defaultSize(width: 1200, height: 800)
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
        WindowGroup("Map", id: LiveMapView.windowID) {
            RootView(
                publicFeeds: liveProvider, directory: directory, airportInfo: airportInfo, mapLayers: mapLayers,
                showsOnlyMap: true)
        }
        .defaultSize(width: 1200, height: 800)
        .modelContainer(Self.sharedContainer)
        // Links from widgets belong in the main window.
        .handlesExternalEvents(matching: [])
        #if os(macOS)
            MenuBarExtra(isInserted: $showsMenuBar) {
                MenuBarContent().modelContainer(Self.sharedContainer)
            } label: {
                // Without its own description VoiceOver reads the symbol's, which is "Airplane Mode".
                if let symbol = NSImage(systemSymbolName: "airplane", accessibilityDescription: "Paperplane") {
                    Image(nsImage: symbol)
                }
            }
        #endif
    }
}

struct RootView: View {
    let publicFeeds: any FlightDataProvider
    let directory: any RouteDirectory
    let airportInfo: any AirportInfoSource
    let mapLayers: any MapLayerSource
    var showsOnlyMap = false
    @AppStorage("receiver") private var receiver = ""
    @AppStorage("units") private var units = UnitSystem.aviation
    @AppStorage("demoData") private var demoData = false

    var body: some View {
        content.environment(\.serverClient, ServerAccount.shared.client)
    }

    @ViewBuilder
    private var content: some View {
        if showsOnlyMap {
            map
        } else {
            tabs.modifier(ServerRefresh())
        }
    }

    private var map: some View {
        LiveMapView(model: makeMapModel(), location: makeLocation(), units: units, isOwnWindow: showsOnlyMap)
            // Rebuild the map when the data source changes.
            .id("\(demoData) \(receiver)")
    }

    private var tabs: some View {
        @Bindable var router = AppRouter.shared
        return TabView(selection: $router.tab) {
            Tab("Map", systemImage: "map", value: AppTab.map) {
                map
            }
            Tab("My Flights", systemImage: "airplane.departure", value: AppTab.flights) {
                MyFlightsView(services: makeFlightServices(), units: units, newFlight: $router.pendingFlight)
                    .id("\(demoData) \(receiver)")
            }
            Tab("Passport", systemImage: "globe", value: AppTab.passport) {
                PassportView(units: units)
            }
            Tab("Airports", systemImage: "building.2", value: AppTab.airports) {
                AirportsView(services: makeAirportServices(), units: units)
                    .id("\(demoData) \(receiver)")
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) {
                SettingsView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .modifier(
            AlertMonitor(
                provider: makeAirportServices().traffic, info: makeAirportServices().info,
                interval: demoData ? 10 : 300)
        )
        // Without this a link opens another window even when this one is already there.
        .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        // Widgets and Live Activities link here.
        .onOpenURL { url in
            // paperplane://map or paperplane://flights, from widgets.
            if url.scheme == "paperplane" { router.tab = url.host() == "map" ? .map : .flights }
        }
    }

    /// Ted Stevens Anchorage International.
    private static let start = Coordinate(latitude: 61.17, longitude: -149.99)

    /// The public feeds, plus the user's own receiver when one is set.
    private var liveProvider: any FlightDataProvider {
        guard let url = LocalReceiverProvider.url(from: receiver) else { return publicFeeds }
        return MergedProvider([LocalReceiverProvider(url: url), publicFeeds])
    }

    private func makeLocation() -> UserLocation {
        demoData ? UserLocation(fixed: Self.start) : UserLocation()
    }

    private func makeAirportServices() -> AirportServices {
        demoData
            ? AirportServices(
                info: MockAirportInfo(), traffic: MockProvider(center: Self.start), layout: MockAirportLayout())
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
            layers: demoData ? MockMapLayers(center: start) : mapLayers,
            otherTraffic: demoData ? MockOtherTraffic(center: start) : PublicOtherTraffic.shared,
            interval: demoData ? 5 : 20
        )
    }
}

struct SettingsView: View {
    @AppStorage("units") private var units = UnitSystem.aviation
    @AppStorage("demoData") private var demoData = false
    @AppStorage("menuBar") private var showsMenuBar = true
    @AppStorage("alertsEnabled") private var alerts = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink("Reminders") { ReminderSettings() }
                    #if os(macOS)
                        Toggle("Show next flight in the menu bar", isOn: $showsMenuBar)
                    #endif
                }
                Section {
                    Toggle("Watched aircraft and airport alerts", isOn: $alerts)
                        .task(id: alerts) {
                            if alerts { _ = await ReminderScheduler.requestPermission() }
                        }
                } footer: {
                    Text(
                        "Take-off, landing and passing overhead for up to five watched aircraft, and new FAA problems "
                            + "at up to five saved airports. Checked every five minutes, only while Paperplane is open."
                    )
                }
                Section("Display") {
                    Picker("Units", selection: $units) {
                        Text("Aviation").tag(UnitSystem.aviation)
                        Text("Metric").tag(UnitSystem.metric)
                        Text("Imperial").tag(UnitSystem.imperial)
                    }
                }
                Section {
                    NavigationLink("My server") { ServerSettingsView() }
                } footer: {
                    Text("Keep flights in step across devices, with history and live links, using a server you run.")
                }
                Section {
                    NavigationLink("My receiver") { ReceiverSettings() }
                } footer: {
                    Text("Add traffic heard by your own ADS-B receiver.")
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
                    Link("Radar and satellite pictures: NOAA", destination: URL(string: "https://www.weather.gov")!)
                    Link("Gliders: Open Glider Network", destination: URL(string: "https://www.glidernet.org")!)
                    Link(
                        "Ships: Fintraffic digitraffic.fi (CC BY 4.0)",
                        destination: URL(string: "https://www.digitraffic.fi")!)
                    Link("Space station orbits: CelesTrak", destination: URL(string: "https://celestrak.org")!)
                    Link("US aircraft registry: FAA", destination: URL(string: "https://registry.faa.gov")!)
                    Link(
                        "US airspace: FAA open data", destination: URL(string: "https://adds-faa.opendata.arcgis.com")!)
                    Link("OpenFlights time zones (ODbL)", destination: URL(string: "https://openflights.org/data")!)
                    Link("Airlines: Wikidata (CC0)", destination: URL(string: "https://www.wikidata.org")!)
                    Link(
                        "Aircraft photos: Wikimedia Commons", destination: URL(string: "https://commons.wikimedia.org")!
                    )
                    Link(
                        "Terminal maps: OpenStreetMap (ODbL)",
                        destination: URL(string: "https://www.openstreetmap.org/copyright")!)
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
