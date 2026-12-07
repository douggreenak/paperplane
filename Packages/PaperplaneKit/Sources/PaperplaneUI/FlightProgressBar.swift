import SwiftUI

/// The airports at either end of a line with an aircraft part of the way along, and what has been flown and what is
/// left beneath. Drawn here for any flight, from the schedule or from a live position.
public struct FlightProgressBar: View {
    private let origin: String
    private let destination: String
    private let fraction: Double
    private let flown: String?
    private let remaining: String?
    private let caption: String?
    private let showsCodes: Bool

    /// `fraction` is 0 at the origin and 1 at the destination. `flown` and `remaining` are ready-made, such as
    /// `1,204 mi · 2h 10m`.
    public init(
        origin: String, destination: String, fraction: Double, flown: String? = nil, remaining: String? = nil,
        caption: String? = nil, showsCodes: Bool = true
    ) {
        self.showsCodes = showsCodes
        self.origin = origin
        self.destination = destination
        self.fraction = min(1, max(0, fraction))
        self.flown = flown
        self.remaining = remaining
        self.caption = caption
    }

    public var body: some View {
        VStack(spacing: Spacing.small) {
            if showsCodes {
                HStack {
                    Text(origin).font(Typography.flightNumber)
                    Spacer()
                    Text(destination).font(Typography.flightNumber)
                }
            }
            track
            if flown != nil || remaining != nil {
                HStack(alignment: .top) {
                    caption(title: "Flown", value: flown, alignment: .leading)
                    Spacer()
                    caption(title: "To go", value: remaining, alignment: .trailing)
                }
            }
            if let caption {
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Flight progress from \(origin) to \(destination)")
        .accessibilityValue(
            "\(Int((fraction * 100).rounded())) percent"
                + [flown.map { ", flown \($0)" }, remaining.map { ", to go \($0)" }].compactMap { $0 }.joined())
    }

    private var track: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let x = width * fraction
            ZStack(alignment: .leading) {
                Capsule().fill(.secondary.opacity(0.25)).frame(height: 6)
                Capsule().fill(Palette.accent.gradient).frame(width: max(6, x), height: 6)
                Circle().fill(Palette.accent).frame(width: 12, height: 12)
                Circle().stroke(.secondary.opacity(0.6), lineWidth: 2).frame(width: 12, height: 12)
                    .offset(x: width - 12)
                Image(systemName: "airplane")
                    .font(.system(size: 22))
                    .foregroundStyle(Palette.accent)
                    .padding(4)
                    .background(.background, in: .circle)
                    .shadow(radius: 1)
                    .offset(x: min(max(0, x - 15), width - 30))
            }
            .frame(height: 30)
            .animation(.smooth, value: fraction)
        }
        .frame(height: 30)
    }

    private func caption(title: LocalizedStringKey, value: String?, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            Text(title).font(Typography.label).foregroundStyle(.secondary)
            Text(value ?? "—").font(Typography.value)
        }
    }
}

#Preview {
    FlightProgressBar(
        origin: "ANC", destination: "SEA", fraction: 0.6, flown: "1,000 mi · 2h 10m", remaining: "640 mi · 1h 20m"
    )
    .padding()
}
