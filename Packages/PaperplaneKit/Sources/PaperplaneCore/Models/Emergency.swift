/// Transponder codes reserved for emergencies.
public enum Emergency: String, CaseIterable, Sendable {
    case hijack = "7500"
    case radioFailure = "7600"
    case general = "7700"

    public var title: String {
        switch self {
        case .hijack: "Unlawful interference (7500)"
        case .radioFailure: "Radio failure (7600)"
        case .general: "General emergency (7700)"
        }
    }
}

extension AircraftState {
    /// Nil unless airborne and squawking an emergency code. These are sometimes set by mistake.
    public var emergency: Emergency? {
        onGround ? nil : squawk.flatMap(Emergency.init(rawValue:))
    }
}
