import PaperplaneCore
import PaperplaneUI
import SwiftUI

struct YearInReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.displayScale) private var displayScale
    let review: YearInReview
    let units: UnitSystem
    @State private var image: Image?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.medium) {
                    ReviewCard(review: review, units: units)
                        .clipShape(.rect(cornerRadius: CornerRadius.card))
                    if let image {
                        ShareLink(item: image, preview: SharePreview("My \(String(review.year))", image: image)) {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.glassProminent)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity)
            }
            .navigationTitle("Year in Review")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                let renderer = ImageRenderer(content: ReviewCard(review: review, units: units))
                renderer.scale = displayScale
                image = renderer.cgImage.map { Image(decorative: $0, scale: displayScale) }
            }
        }
        #if os(macOS)
            .frame(minWidth: 440, minHeight: 620)
        #endif
    }
}

struct ReviewCard: View {
    let review: YearInReview
    let units: UnitSystem

    var body: some View {
        let stats = review.stats
        VStack(alignment: .leading, spacing: Spacing.medium) {
            Text(String(review.year)).font(.system(size: 56, weight: .heavy, design: .rounded))
            fact(
                "\(stats.flights.count) \(stats.flights.count == 1 ? "flight" : "flights")",
                review.previous.map { comparison(stats.flights.count - $0.flights.count) })
            fact(
                FlightFormat.distance(stats.distance, units: units),
                "\(review.timesAroundEarth.formatted(.number.precision(.fractionLength(1)))) times around the Earth")
            fact(FlightFormat.duration(stats.airTime), "in the air")
            if let month = review.busiestMonth {
                fact(Calendar.current.monthSymbols[month - 1], "was your busiest month")
            }
            if let airport = stats.airports.first {
                fact(airport.name, "saw you most, \(airport.count) times")
            }
            if let airline = stats.airlines.first {
                fact(airline.name, "was your top airline")
            }
            if !review.newAirports.isEmpty {
                fact(
                    "\(review.newAirports.count) new \(review.newAirports.count == 1 ? "airport" : "airports")",
                    review.newAirports.prefix(8).joined(separator: " "))
            }
            if !review.newCountries.isEmpty {
                fact(
                    "\(review.newCountries.count) new \(review.newCountries.count == 1 ? "country" : "countries")",
                    review.newCountries.prefix(4).map(PassportView.countryName).joined(separator: ", "))
            }
            Text("Paperplane").font(.caption).opacity(0.6)
        }
        .foregroundStyle(.white)
        .padding(Spacing.large)
        .frame(width: 340, alignment: .leading)
        .background(
            LinearGradient(
                colors: [Color(red: 0.1, green: 0.35, blue: 0.45), Color(red: 0.35, green: 0.1, blue: 0.4)],
                startPoint: .top, endPoint: .bottom))
    }

    private func comparison(_ change: Int) -> String {
        change == 0
            ? "the same as the year before" : "\(abs(change)) \(change > 0 ? "more" : "fewer") than the year before"
    }

    private func fact(_ headline: String, _ detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(headline).font(.title2.bold())
            if let detail { Text(detail).font(.subheadline).opacity(0.8) }
        }
    }
}
