import PaperplaneCore
import SwiftUI

extension EnvironmentValues {
    @Entry public var aircraftPhotos: any AircraftPhotoSource = CommonsPhotos.shared
}

/// A photograph of one airframe with its credit, in a form. Disappears when there isn't one.
public struct AircraftPhotoSection: View {
    @Environment(\.aircraftPhotos) private var source
    private let registration: String
    @State private var found: Found = .looking

    private enum Found {
        case looking, nothing
        case photo(AircraftPhoto)
    }

    public init(registration: String) {
        self.registration = registration
    }

    public var body: some View {
        switch found {
        case .looking:
            Section {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task(id: registration) {
                        let photo = try? await source.photos(registration: registration).first
                        guard !Task.isCancelled else { return }
                        found = photo.map(Found.photo) ?? .nothing
                    }
            }
        case .nothing:
            EmptyView()
        case .photo(let photo):
            Section {
                AsyncImage(url: photo.image) { phase in
                    switch phase {
                    case .success(let image): image.resizable().scaledToFit()
                    case .failure:
                        Text("The photo couldn't be loaded.").font(.footnote).foregroundStyle(.secondary)
                    default: ProgressView().frame(maxWidth: .infinity, minHeight: 160)
                    }
                }
                .clipShape(.rect(cornerRadius: CornerRadius.control))
                .accessibilityLabel("Photo of \(registration)")
                Link(photo.credit, destination: photo.page)
                    .font(.caption)
            } footer: {
                Text("From Wikimedia Commons. Tap the credit for the full credit and license.")
            }
        }
    }
}
