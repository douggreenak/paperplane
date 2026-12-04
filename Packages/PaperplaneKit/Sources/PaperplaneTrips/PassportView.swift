import Charts
import MapKit
import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

/// Lifetime and yearly totals over flown flights.
public struct PassportView: View {
    @Query private var records: [FollowedFlight]
    @State private var year: Int?
    @State private var reviewing: Int?
    private let units: UnitSystem

    public init(units: UnitSystem = .aviation) {
        self.units = units
    }

    public var body: some View {
        let flights = records.compactMap { try? $0.flight() }
        let years = FlightStats.years(flights)
        let stats = FlightStats(flights, year: year.flatMap { years.contains($0) ? $0 : nil })
        NavigationStack {
            Group {
                if years.isEmpty {
                    ContentUnavailableView(
                        "No Flown Flights Yet", systemImage: "globe",
                        description: Text("Statistics appear once a flight you've added has landed."))
                } else {
                    content(stats, years: years)
                }
            }
            .navigationTitle("Passport")
            .sheet(isPresented: Binding(get: { reviewing != nil }, set: { if !$0 { reviewing = nil } })) {
                if let reviewing, let review = YearInReview(flights, year: reviewing) {
                    YearInReviewView(review: review, units: units)
                }
            }
        }
    }

    private func content(_ stats: FlightStats, years: [Int]) -> some View {
        Form {
            Picker("Period", selection: $year) {
                Text("All time").tag(Int?.none)
                ForEach(years, id: \.self) { Text(String($0)).tag(Int?.some($0)) }
            }
            Section {
                totals(stats)
                if let year, years.contains(year) {
                    Button("\(String(year)) in review", systemImage: "sparkles") { reviewing = year }
                }
            }
            Section("Where you've flown") {
                FlightMap(flights: stats.flights)
                    .frame(height: 260)
                    .clipShape(.rect(cornerRadius: CornerRadius.control))
                    .id(year)
            }
            if year != nil {
                Section("Flights by month") {
                    Chart(Array(stats.monthly.enumerated()), id: \.offset) { month, count in
                        BarMark(
                            x: .value("Month", Calendar.current.shortMonthSymbols[month]),
                            y: .value("Flights", count))
                    }
                    .frame(height: 140)
                }
            }
            records(stats)
            top("Airports", stats.airports)
            top("Routes", stats.routes)
            top("Airlines", stats.airlines)
            if !stats.countries.isEmpty {
                Section("Countries") {
                    Text(stats.countries.map(Self.countryName).joined(separator: ", "))
                }
            }
            Section {
                ShareSummary(stats: stats, period: year.map(String.init) ?? "All time", units: units)
            } footer: {
                Text("Distances are great-circle. CO₂ is a rough estimate for an economy seat.")
            }
        }
        .formStyle(.grouped)
    }

    private func totals(_ stats: FlightStats) -> some View {
        Grid(alignment: .leading, horizontalSpacing: Spacing.medium, verticalSpacing: Spacing.medium) {
            GridRow {
                Metric("Flights", value: stats.flights.count.formatted())
                Metric("Distance", value: FlightFormat.distance(stats.distance, units: units))
            }
            GridRow {
                Metric("Time in the air", value: FlightFormat.duration(stats.airTime))
                Metric("Airports", value: stats.airports.count.formatted())
            }
            GridRow {
                Metric("Countries", value: stats.countries.count.formatted())
                Metric("CO₂ (rough)", value: "\(Int(stats.carbonKilograms.rounded()).formatted()) kg")
            }
            GridRow {
                // Only flights with a tail number can be counted.
                Metric("Aircraft", value: stats.aircraft > 0 ? stats.aircraft.formatted() : nil)
            }
        }
    }

    @ViewBuilder
    private func records(_ stats: FlightStats) -> some View {
        if let longest = stats.longest, let shortest = stats.shortest {
            Section("Records") {
                LabeledContent("Longest", value: describe(longest))
                LabeledContent("Shortest", value: describe(shortest))
            }
        }
    }

    private func describe(_ flight: Flight) -> String {
        "\(flight.origin.airport.code) – \(flight.destination.airport.code), "
            + FlightFormat.distance(flight.distance, units: units)
    }

    @ViewBuilder
    private func top(_ title: LocalizedStringKey, _ counts: [FlightStats.Count]) -> some View {
        if !counts.isEmpty {
            Section(title) {
                ForEach(counts.prefix(5)) { item in
                    LabeledContent(item.name, value: item.count.formatted())
                }
            }
        }
    }

    static func countryName(_ code: String) -> String {
        Locale.current.localizedString(forRegionCode: code) ?? code
    }
}

/// Every route flown, drawn as great circles.
struct FlightMap: View {
    let flights: [Flight]

    var body: some View {
        // One line per pair of airports, however often it was flown.
        let routes = Array(
            Dictionary(
                flights.map { ([$0.origin.airport.code, $0.destination.airport.code].sorted().joined(), $0) },
                uniquingKeysWith: { first, _ in first }
            ).values)
        let airports = Array(Set(flights.flatMap { [$0.origin.airport, $0.destination.airport] }))
        Map {
            ForEach(routes) { flight in
                MapPolyline(
                    coordinates: [location(flight.origin.airport), location(flight.destination.airport)],
                    contourStyle: .geodesic
                )
                .stroke(Palette.accent, lineWidth: 2)
            }
            ForEach(airports, id: \.self) { airport in
                Annotation(airport.code, coordinate: location(airport)) {
                    Circle().fill(Palette.accent).stroke(.white, lineWidth: 1.5).frame(width: 9, height: 9)
                }
            }
        }
        .mapStyle(.standard(elevation: .realistic))
    }

    private func location(_ airport: Airport) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: airport.coordinate.latitude, longitude: airport.coordinate.longitude)
    }
}

/// A card summarising the period, shareable as an image.
private struct ShareSummary: View {
    @Environment(\.displayScale) private var displayScale
    let stats: FlightStats
    let period: String
    let units: UnitSystem
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                ShareLink(item: image, preview: SharePreview("My flights, \(period)", image: image)) {
                    Label("Share \(period) summary", systemImage: "square.and.arrow.up")
                }
            } else {
                ProgressView()
            }
        }
        .task(id: key) { render() }
    }

    private var key: String { "\(period) \(stats.flights.count) \(stats.distance) \(units.rawValue)" }

    private func render() {
        let renderer = ImageRenderer(content: SummaryCard(stats: stats, period: period, units: units))
        renderer.scale = displayScale
        image = renderer.cgImage.map { Image(decorative: $0, scale: displayScale) }
    }
}

struct SummaryCard: View {
    let stats: FlightStats
    let period: String
    let units: UnitSystem

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(period).font(.title3.weight(.semibold)).opacity(0.8)
            Text("\(stats.flights.count) \(stats.flights.count == 1 ? "flight" : "flights")")
                .font(.system(size: 44, weight: .bold, design: .rounded))
            line("Distance", FlightFormat.distance(stats.distance, units: units))
            line("Time in the air", FlightFormat.duration(stats.airTime))
            line("Airports", stats.airports.count.formatted())
            line("Countries", stats.countries.count.formatted())
            if let airport = stats.airports.first { line("Most visited", airport.name) }
            if let route = stats.routes.first { line("Favourite route", route.name) }
            Text("Paperplane").font(.caption).opacity(0.6)
        }
        .foregroundStyle(.white)
        .padding(Spacing.large)
        .frame(width: 360, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color(red: 0.05, green: 0.2, blue: 0.5), Color(red: 0.25, green: 0.1, blue: 0.45)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    private func line(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label).opacity(0.75)
            Spacer()
            Text(value).bold()
        }
    }
}
