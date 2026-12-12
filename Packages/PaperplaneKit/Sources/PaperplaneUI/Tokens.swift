import PaperplaneCore
import SwiftUI

public enum Spacing {
    public static let xSmall: CGFloat = 4
    public static let small: CGFloat = 8
    public static let medium: CGFloat = 16
    public static let large: CGFloat = 24
}

public enum CornerRadius {
    public static let card: CGFloat = 24
    public static let control: CGFloat = 14
}

/// Semantic colors built on system colors so they adapt to light, dark and increased contrast.
public enum Palette {
    public static let accent = Color.blue
    public static let onTime = Color.mint
    public static let delayed = Color.orange
    public static let disrupted = Color.red
    public static let neutral = Color.gray
    public static let aircraft = Color.yellow
    public static let aircraftSelected = Color.red
    public static let watched = Color.purple
}

public enum Typography {
    public static let flightNumber = Font.system(.title2, design: .rounded, weight: .bold)
    public static let value = Font.system(.body, design: .rounded, weight: .semibold).monospacedDigit()
    public static let label = Font.caption.weight(.medium)
}

extension FlightStatus {
    public var title: LocalizedStringKey {
        switch self {
        case .scheduled: "Scheduled"
        case .boarding: "Boarding"
        case .departed: "Departed"
        case .enRoute: "En Route"
        case .landed: "Landed"
        case .arrived: "Arrived"
        case .cancelled: "Cancelled"
        case .diverted: "Diverted"
        case .unknown: "Unknown"
        }
    }

    public var symbol: String {
        switch self {
        case .scheduled: "clock"
        case .boarding: "figure.walk"
        case .departed, .enRoute: "airplane"
        case .landed, .arrived: "checkmark.circle"
        case .cancelled: "xmark.circle"
        case .diverted: "arrow.triangle.branch"
        case .unknown: "questionmark.circle"
        }
    }

    public var tint: Color {
        switch self {
        case .scheduled, .unknown: Palette.neutral
        case .boarding, .departed, .enRoute: Palette.accent
        case .landed, .arrived: Palette.onTime
        case .cancelled, .diverted: Palette.disrupted
        }
    }
}
