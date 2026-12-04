import Foundation

public enum CabinClass: String, Codable, CaseIterable, Sendable {
    case economy
    case premiumEconomy
    case business
    case first

    public var title: String {
        switch self {
        case .economy: "Economy"
        case .premiumEconomy: "Premium economy"
        case .business: "Business"
        case .first: "First"
        }
    }

    /// Reads the names other apps use.
    public init?(label: String) {
        let text = label.lowercased().filter(\.isLetter)
        switch text {
        case "economy", "coach": self = .economy
        case "premiumeconomy", "economyplus": self = .premiumEconomy
        case "business": self = .business
        case "first": self = .first
        default: return nil
        }
    }
}

/// What's particular to the traveller rather than the flight.
public struct Booking: Codable, Hashable, Sendable {
    public var seat: String?
    public var confirmationCode: String?
    public var cabin: CabinClass?
    public var tags: [String]?

    public init(seat: String? = nil, confirmationCode: String? = nil, cabin: CabinClass? = nil, tags: [String] = []) {
        self.seat = seat
        self.confirmationCode = confirmationCode
        self.cabin = cabin
        self.tags = tags.isEmpty ? nil : tags
    }

    public var isEmpty: Bool { seat == nil && confirmationCode == nil && cabin == nil && (tags ?? []).isEmpty }

    /// Splits on commas, dropping blanks and repeats.
    public static func tags(from text: String) -> [String] {
        var seen: Set<String> = []
        return text.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}
