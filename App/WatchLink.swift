#if os(iOS)
    import PaperplaneCore
    import WatchConnectivity

    /// Hands upcoming flights to the watch app. The system delivers the latest set whenever it next can.
    final class WatchLink: NSObject, WCSessionDelegate, @unchecked Sendable {
        static let shared = WatchLink()

        private let lock = NSLock()
        private var pending: [GlanceFlight]?

        private override init() {
            super.init()
            guard WCSession.isSupported() else { return }
            WCSession.default.delegate = self
            WCSession.default.activate()
        }

        func send(_ flights: [GlanceFlight]) {
            lock.withLock { pending = flights }
            flush()
        }

        private func flush() {
            guard WCSession.isSupported() else { return }
            let session = WCSession.default
            // The update itself fails when there's no watch app, so there's no need to check first.
            guard session.activationState == .activated, session.isPaired,
                let flights = lock.withLock({ pending })
            else { return }
            // A failure leaves the previous set on the watch; the next sync tries again.
            try? session.updateApplicationContext(GlanceStore.message(flights))
        }

        func session(
            _ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: (any Error)?
        ) {
            flush()
        }

        func sessionWatchStateDidChange(_ session: WCSession) {
            flush()
        }

        func sessionDidBecomeInactive(_ session: WCSession) {}

        func sessionDidDeactivate(_ session: WCSession) {
            session.activate()
        }
    }
#endif
