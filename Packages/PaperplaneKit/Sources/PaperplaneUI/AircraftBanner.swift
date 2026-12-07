import PaperplaneCore
import SwiftUI

/// A wide photograph of the airframe, when there is one, with the flight's name over a shaded bottom edge. Without a
/// photograph the same space shows a plain colour wash, so the layout doesn't change.
public struct AircraftBanner<Overlay: View>: View {
    @Environment(\.aircraftPhotos) private var source
    private let registration: String?
    private let overlay: Overlay
    @State private var photo: AircraftPhoto?

    public init(registration: String?, @ViewBuilder overlay: () -> Overlay) {
        self.registration = registration
        self.overlay = overlay()
    }

    public var body: some View {
        ZStack(alignment: .bottomLeading) {
            background
            LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            overlay
                .foregroundStyle(.white)
                .padding(Spacing.medium)
            if let photo {
                Link(photo.credit, destination: photo.page)
                    .font(.system(size: 9))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
                    .padding(.horizontal, Spacing.small)
                    .padding(.vertical, 2)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .frame(height: 190)
        .frame(maxWidth: .infinity)
        .clipped()
        .task(id: registration) {
            photo = nil
            guard let registration else { return }
            let found = try? await source.photos(registration: registration).first
            guard !Task.isCancelled else { return }
            photo = found
        }
    }

    @ViewBuilder
    private var background: some View {
        if let photo {
            AsyncImage(url: photo.image) { phase in
                switch phase {
                case .success(let image):
                    image.resizable().scaledToFill()
                        .accessibilityLabel("Photo of \(registration ?? "the aircraft")")
                default: wash
                }
            }
        } else {
            wash
        }
    }

    private var wash: some View {
        LinearGradient(
            colors: [Palette.accent.opacity(0.85), Color.indigo.opacity(0.9)], startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .overlay(alignment: .topTrailing) {
            Image(systemName: "airplane")
                .font(.system(size: 90))
                .foregroundStyle(.white.opacity(0.12))
                .rotationEffect(.degrees(-20))
                .padding()
        }
    }
}
