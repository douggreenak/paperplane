import SwiftUI

/// A small tag above an aircraft naming its airline by the three letters at the start of its callsign. These are
/// drawn here, not airline logos, which are trademarks that no free source licenses.
struct AirlineBadge: View {
    let code: String

    /// `ASA65` gives `ASA`. Callsigns without an airline prefix, such as tail numbers, give nothing.
    nonisolated static func code(from callsign: String?) -> String? {
        guard let callsign else { return nil }
        let text = callsign.trimmingCharacters(in: .whitespaces).uppercased()
        let letters = text.prefix { $0.isLetter }
        guard letters.count == 3, text.dropFirst(3).first?.isNumber == true else { return nil }
        return String(letters)
    }

    /// The same airline always gets the same colour.
    private var color: Color {
        let seed = code.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 360 }
        return Color(hue: Double(seed) / 360, saturation: 0.55, brightness: 0.55)
    }

    var body: some View {
        Text(code)
            .font(.system(size: 9, weight: .bold, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(color, in: .capsule)
            .overlay(Capsule().stroke(.white.opacity(0.8), lineWidth: 0.5))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
