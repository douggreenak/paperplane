import PaperplaneCore
import SwiftUI

public struct StatusBadge: View {
    private let status: FlightStatus

    public init(_ status: FlightStatus) {
        self.status = status
    }

    public var body: some View {
        Text(status.title)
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
