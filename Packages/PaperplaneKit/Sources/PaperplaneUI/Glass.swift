import SwiftUI

/// Liquid Glass behind content, replaced with an opaque fill under Reduce Transparency.
struct GlassSurface<S: Shape>: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var shape: S
    var interactive: Bool

    func body(content: Content) -> some View {
        if reduceTransparency {
            content
                .background(.background, in: shape)
                .overlay(shape.stroke(.separator))
        } else {
            content.glassEffect(.regular.interactive(interactive), in: shape)
        }
    }
}

extension View {
    public func glassSurface(
        in shape: some Shape = .rect(cornerRadius: CornerRadius.card),
        interactive: Bool = false
    ) -> some View {
        modifier(GlassSurface(shape: shape, interactive: interactive))
    }
}

public struct GlassCard<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        content
            .padding(Spacing.medium)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassSurface()
    }
}

/// A short message floating over content, such as a data warning.
public struct GlassPill: View {
    private let text: String
    private let systemImage: String

    public init(_ text: String, systemImage: String) {
        self.text = text
        self.systemImage = systemImage
    }

    public var body: some View {
        Label(text, systemImage: systemImage)
            .font(Typography.label)
            .padding(.horizontal, Spacing.medium)
            .padding(.vertical, Spacing.small)
            .glassSurface(in: .capsule)
    }
}
