#if os(iOS)
    import ActivityKit

    /// A flight on the Lock Screen and in the Dynamic Island. Without a push server the content only changes
    /// while the app is open; the countdown and progress bar advance on their own.
    public struct FlightActivityAttributes: ActivityAttributes {
        public struct ContentState: Codable, Hashable, Sendable {
            public var flight: GlanceFlight

            public init(flight: GlanceFlight) {
                self.flight = flight
            }
        }

        public var flightID: String

        public init(flightID: String) {
            self.flightID = flightID
        }
    }
#endif
