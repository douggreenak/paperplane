import MapKit
import PaperplaneCore
import PaperplaneUI
import SwiftUI

/// The result of loading one section of the page.
private enum Loaded<Value: Sendable>: Sendable {
    case loading
    case value(Value)
    case failed
}

public struct AirportPage: View {
    @AppStorage(SavedAirports.key) private var saved = ""
    private let airport: Airport
    private let services: AirportServices
    private let units: UnitSystem

    @State private var metar = Loaded<Metar?>.loading
    @State private var taf = Loaded<Taf?>.loading
    @State private var notices = Loaded<[AirportNotice]>.loading
    @State private var traffic: Loaded<[AircraftState]>?
    @State private var showsArrivals = false

    private static let trafficRadius = 30 * UnitConversion.metersPerNauticalMile

    public init(airport: Airport, services: AirportServices, units: UnitSystem = .aviation) {
        self.airport = airport
        self.services = services
        self.units = units
    }

    public var body: some View {
        Form {
            overview
            if airport.hasFAAStatus { statusSection }
            usualDepartures
            if let code = airport.iata { AirportOnTimeSection(code: code) }
            weatherSection
            forecastSection
            trafficSection
            runwaySection
        }
        .formStyle(.grouped)
        .navigationTitle(airport.code)
        .toolbar {
            let isSaved = SavedAirports(storage: saved).contains(airport.code)
            Button(isSaved ? "Remove from saved" : "Save airport", systemImage: isSaved ? "star.fill" : "star") {
                saved = SavedAirports(storage: saved).toggling(airport.code)
            }
        }
        .refreshable { await load() }
        .task(id: airport) { await load() }
    }

    private func load() async {
        async let metar = fetch { try await icao.asyncMap { try await services.info.metar(icao: $0) } }
        async let taf = fetch { try await icao.asyncMap { try await services.info.taf(icao: $0) } }
        async let notices = fetch {
            airport.hasFAAStatus ? try await services.info.notices(iata: airport.code) : []
        }
        let results = await (metar, taf, notices)
        guard !Task.isCancelled else { return }
        (self.metar, self.taf, self.notices) = results
    }

    private var icao: String? { airport.icao }

    private func fetch<T: Sendable>(_ body: () async throws -> T) async -> Loaded<T> {
        do {
            return .value(try await body())
        } catch {
            return .failed
        }
    }

    private var overview: some View {
        Section {
            VStack(alignment: .leading, spacing: Spacing.small) {
                Text(airport.name).font(.headline)
                Text([airport.city, airport.iata, airport.icao].compactMap { $0 }.joined(separator: " · "))
                    .foregroundStyle(.secondary)
                if let zone = airport.timeZone {
                    TimelineView(.everyMinute) { timeline in
                        Text("Local time \(time(timeline.date, in: zone))")
                    }
                }
                if let elevation = airport.elevation ?? services.airports.airport(code: airport.code)?.elevation {
                    Text("Elevation \(units.altitude(meters: elevation))").foregroundStyle(.secondary)
                }
            }
            let center = CLLocationCoordinate2D(
                latitude: airport.coordinate.latitude, longitude: airport.coordinate.longitude)
            Map(
                initialPosition: .region(
                    MKCoordinateRegion(center: center, latitudinalMeters: 7000, longitudinalMeters: 7000))
            )
            .mapStyle(.hybrid)
            .frame(height: 200)
            .clipShape(.rect(cornerRadius: CornerRadius.control))
            .id(airport)
            NavigationLink {
                AirportLayoutView(airport: airport, source: services.layout)
            } label: {
                Label("Terminals and gates", systemImage: "map")
            }
        }
    }

    private func time(_ date: Date, in zone: TimeZone) -> String {
        var style = Date.FormatStyle.dateTime.hour().minute().timeZone()
        style.timeZone = zone
        return date.formatted(style)
    }

    /// What usually leaves or lands next. It says nothing of delays, cancellations or gates.
    @ViewBuilder
    private var usualDepartures: some View {
        let schedule = ScheduleDatabase.bundled
        let departures = schedule.upcomingDepartures(from: airport, after: .now, limit: 8).map {
            (id: $0.flight.id, flight: $0.flight, time: $0.departure, other: $0.flight.destination)
        }
        let arrivals = schedule.upcomingArrivals(at: airport, after: .now, airports: services.airports, limit: 8).map {
            (id: $0.flight.id, flight: $0.flight, time: $0.arrival, other: $0.flight.origin)
        }
        let rows = showsArrivals ? arrivals : departures
        if let zone = airport.timeZone, !departures.isEmpty || !arrivals.isEmpty {
            Section {
                Picker("Board", selection: $showsArrivals) {
                    Text("Departures").tag(false)
                    Text("Arrivals").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                ForEach(rows, id: \.id) { item in
                    LabeledContent {
                        Text(item.time.formatted(Date.FormatStyle(timeZone: zone).hour().minute()))
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(item.flight.designator) \(showsArrivals ? "from" : "to") \(item.other)")
                            if let city = services.airports.airport(code: item.other)?.city {
                                Text(city).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                if rows.isEmpty {
                    Text("Nothing more in the next day.").foregroundStyle(.secondary)
                }
            } header: {
                Text("Usual \(showsArrivals ? "arrivals" : "departures")")
            } footer: {
                Text(
                    "US airlines' usual schedules from the month to \(schedule.period?.lastMonth ?? "recently") "
                        + "(US Department of Transportation). This is not live: flights may be late, changed or cancelled."
                )
            }
        }
    }

    private var statusSection: some View {
        Section("Delays and closures (FAA)") {
            switch notices {
            case .loading: ProgressView()
            case .failed: Text("FAA status isn't available.").foregroundStyle(.secondary)
            case .value(let list) where list.isEmpty:
                Label("No FAA notices for this airport.", systemImage: "checkmark.circle")
            case .value(let list):
                ForEach(list, id: \.self) { notice in
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Label(notice.title, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(notice.kind == .groundStop ? Palette.disrupted : Palette.delayed)
                        ForEach(notice.details, id: \.self) { detail in
                            Text("\(detail.label): \(detail.value)").font(.caption)
                        }
                        if notice.kind == .closure {
                            // Many closure notices only restrict some kinds of traffic.
                            Text("Read the notice: it may apply only to some aircraft.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }

    private var weatherSection: some View {
        Section("Weather") {
            switch metar {
            case .loading: ProgressView()
            case .failed: Text("Weather isn't available.").foregroundStyle(.secondary)
            case .value(nil): Text("This airport doesn't report weather.").foregroundStyle(.secondary)
            case .value(let report?): current(report)
            }
        }
    }

    @ViewBuilder
    private func current(_ report: Metar) -> some View {
        if let category = report.category {
            LabeledContent("Flight category") {
                Text(category.rawValue)
                    .bold()
                    .foregroundStyle(
                        category == .vfr ? Palette.onTime : category == .mvfr ? Palette.accent : Palette.disrupted)
            }
        }
        if let temperature = report.temperature {
            LabeledContent("Temperature", value: WeatherFormat.temperature(temperature, units: units))
        }
        if let dewPoint = report.dewPoint {
            LabeledContent("Dew point", value: WeatherFormat.temperature(dewPoint, units: units))
        }
        if let wind = report.wind {
            LabeledContent("Wind", value: WeatherFormat.wind(wind, units: units))
        }
        if let visibility = report.visibility {
            LabeledContent("Visibility", value: "\(visibility) mi")
        }
        if let pressure = report.pressure {
            LabeledContent("Pressure", value: WeatherFormat.pressure(pressure, units: units))
        }
        LabeledContent("Clouds", value: WeatherFormat.clouds(report.clouds, units: units))
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text(report.raw).font(.caption.monospaced()).textSelection(.enabled)
            Text("Observed \(report.observed, format: .relative(presentation: .named))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var forecastSection: some View {
        if case .value(let forecast?) = taf {
            Section("Forecast") {
                ForEach(forecast.periods, id: \.self) { period in
                    VStack(alignment: .leading, spacing: Spacing.xSmall) {
                        Text(heading(period)).font(Typography.label)
                        Text(summary(period)).font(.callout)
                    }
                    .accessibilityElement(children: .combine)
                }
                DisclosureGroup("Full text") {
                    Text(forecast.raw).font(.caption.monospaced()).textSelection(.enabled)
                }
            }
        }
    }

    private func heading(_ period: ForecastPeriod) -> String {
        var style = Date.FormatStyle.dateTime.weekday().hour()
        style.timeZone = airport.timeZone ?? .current
        let change = [period.change, period.probability.map { "\($0)%" }].compactMap { $0 }.joined(separator: " ")
        let span = "\(period.from.formatted(style)) to \(period.to.formatted(style))"
        return change.isEmpty ? span : "\(span) · \(change)"
    }

    private func summary(_ period: ForecastPeriod) -> String {
        [
            period.wind.map { "Wind \(WeatherFormat.wind($0, units: units))" },
            period.visibility.map { "Visibility \($0) mi" },
            period.weather,
            period.clouds.isEmpty ? nil : WeatherFormat.clouds(period.clouds, units: units),
        ]
        .compactMap { $0 }
        .joined(separator: " · ")
    }

    private var trafficSection: some View {
        Section("Aircraft within \(units.distance(meters: Self.trafficRadius))") {
            switch traffic {
            case nil:
                // Loaded on request because it spends from the feeds' daily limits.
                Button("Show live traffic") { Task { await loadTraffic() } }
            case .loading: ProgressView()
            case .failed:
                Text("The flight feeds didn't answer.").foregroundStyle(.secondary)
                Button("Try again") { Task { await loadTraffic() } }
            case .value(let states):
                if states.isEmpty {
                    Text("No airborne aircraft received.").foregroundStyle(.secondary)
                }
                ForEach(states.prefix(25)) { state in
                    LabeledContent {
                        Text(describe(state)).font(.caption)
                    } label: {
                        Text(state.callsign ?? state.id.value.uppercased())
                    }
                }
                Button("Refresh") { Task { await loadTraffic() } }
            }
        }
    }

    private func loadTraffic() async {
        traffic = .loading
        let radius = Self.trafficRadius
        let span = radius / 111_000 * 2
        let box = BoundingBox(
            center: airport.coordinate,
            latitudeSpan: span,
            longitudeSpan: min(360, span / max(0.1, cos(airport.coordinate.latitude * .pi / 180)))
        )
        traffic = await fetch {
            try await services.traffic.snapshot(in: box).aircraft
                .filter { !$0.onGround && $0.coordinate.distance(to: airport.coordinate) <= radius }
                .sorted {
                    $0.coordinate.distance(to: airport.coordinate) < $1.coordinate.distance(to: airport.coordinate)
                }
        }
    }

    private func describe(_ state: AircraftState) -> String {
        let trend =
            switch state.verticalRate ?? 0 {
            case ..<(-1.5): "descending"
            case 1.5...: "climbing"
            default: "level"
            }
        return [state.altitude.map { units.altitude(meters: $0) }, trend].compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder
    private var runwaySection: some View {
        let runways = services.runways.runways(at: airport)
        if !runways.isEmpty {
            Section("Runways") {
                ForEach(runways, id: \.self) { runway in
                    LabeledContent(runway.name) {
                        Text(
                            [
                                runway.length.map {
                                    units == .metric ? "\(Int($0.rounded())) m" : units.altitude(meters: $0)
                                },
                                runway.surface,
                                runway.isLighted ? "lit" : nil,
                            ]
                            .compactMap { $0 }
                            .joined(separator: " · "))
                    }
                }
            }
        }
    }
}

extension Optional where Wrapped: Sendable {
    /// `map` for an async transform whose result is itself optional.
    fileprivate func asyncMap<T>(_ transform: (Wrapped) async throws -> T?) async rethrows -> T? {
        guard let self else { return nil }
        return try await transform(self)
    }
}
