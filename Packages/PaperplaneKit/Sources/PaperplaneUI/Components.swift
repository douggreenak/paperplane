import PaperplaneCore
import SwiftUI

public struct StatusBadge: View {
    private let status: FlightStatus

    public init(_ status: FlightStatus) {
        self.status = status
    }

    public var body: some View {
        // The symbol means the status doesn't rest on color alone.
        Label(status.title, systemImage: status.symbol)
            .font(Typography.label)
            .padding(.horizontal, Spacing.small)
            .padding(.vertical, Spacing.xSmall)
            .background(status.tint.opacity(0.2), in: .capsule)
    }
}

/// A labelled reading, such as altitude or speed.
public struct Metric: View {
    private let label: LocalizedStringKey
    private let value: String?

    public init(_ label: LocalizedStringKey, value: String?) {
        self.label = label
        self.value = value
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text(label)
                .font(Typography.label)
                .foregroundStyle(.secondary)
            Text(value ?? "—")
                .font(Typography.value)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// An airport code in a column that widens with the text size.
public struct AirportCode: View {
    @ScaledMetric(relativeTo: .headline) private var width: CGFloat = 48
    private let code: String

    public init(_ code: String) {
        self.code = code
    }

    public var body: some View {
        Text(code).font(.headline.monospaced()).lineLimit(1).frame(minWidth: width, alignment: .leading)
    }
}

/// Metrics in equal columns, or one to a line at accessibility text sizes, where columns would cut the values off.
public struct MetricGrid<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private let columns: Int
    private let content: Content

    public init(columns: Int, @ViewBuilder content: () -> Content) {
        self.columns = columns
        self.content = content()
    }

    public var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(), spacing: Spacing.medium, alignment: .topLeading),
                count: typeSize.isAccessibilitySize ? 1 : columns),
            alignment: .leading, spacing: Spacing.small
        ) {
            content
        }
    }
}
