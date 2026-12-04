import PaperplaneCore
import SwiftUI

/// Every design system component on one screen, for checking appearance modes.
public struct ComponentGallery: View {
    public init() {}

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.large) {
                GlassCard {
                    VStack(alignment: .leading, spacing: Spacing.small) {
                        Text("AS65").font(Typography.flightNumber)
                        HStack {
                            Metric("Altitude", value: "35,000 ft")
                            Metric("Speed", value: "450 kt")
                            Metric("Squawk", value: nil)
                        }
                    }
                }
                GlassPill("Partial coverage", systemImage: "exclamationmark.triangle")
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 100))], alignment: .leading) {
                    ForEach(FlightStatus.allCases, id: \.self) { StatusBadge($0) }
                }
                GlassEffectContainer {
                    HStack {
                        Button("Glass") {}.buttonStyle(.glass)
                        Button("Prominent") {}.buttonStyle(.glassProminent)
                    }
                }
            }
            .padding(Spacing.medium)
        }
        .background(
            LinearGradient(colors: [.blue.opacity(0.35), .purple.opacity(0.25)], startPoint: .top, endPoint: .bottom)
        )
        .navigationTitle("Components")
    }
}

#Preview("Light") {
    ComponentGallery().preferredColorScheme(.light)
}

#Preview("Dark") {
    ComponentGallery().preferredColorScheme(.dark)
}
