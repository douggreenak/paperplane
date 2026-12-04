import Foundation

public protocol TimeSource: Sendable {
    func now() -> Date
    func sleep(for seconds: TimeInterval) async throws
}

public struct SystemTimeSource: TimeSource {
    public init() {}

    public func now() -> Date { Date() }

    public func sleep(for seconds: TimeInterval) async throws {
        try await Task.sleep(for: .seconds(seconds))
    }
}

/// Spaces requests apart and enforces a rolling 24-hour budget.
///
/// The budget is held in memory, so it resets when the app relaunches. The server's own limit still applies.
public actor RateLimiter {
    private let minimumInterval: TimeInterval
    private let dailyBudget: Int?
    private let clock: any TimeSource
    private var nextSlot = Date.distantPast
    private var spent: [(time: Date, cost: Int)] = []

    private static let window: TimeInterval = 86_400

    public init(minimumInterval: TimeInterval, dailyBudget: Int? = nil, clock: any TimeSource = SystemTimeSource()) {
        self.minimumInterval = minimumInterval
        self.dailyBudget = dailyBudget
        self.clock = clock
    }

    /// Units left in the current window, or nil when there is no budget.
    public var remainingBudget: Int? {
        guard let dailyBudget else { return nil }
        prune()
        return max(0, dailyBudget - spent.reduce(0) { $0 + $1.cost })
    }

    /// Waits for the next free slot. Throws `HTTPError.rateLimited` when the budget is used up.
    public func acquire(cost: Int = 1) async throws {
        let now = clock.now()
        if let remaining = remainingBudget, remaining < cost {
            let retryAfter = spent.first.map { $0.time.addingTimeInterval(Self.window).timeIntervalSince(now) }
            throw HTTPError.rateLimited(retryAfter: retryAfter)
        }
        // Reserve before suspending so concurrent callers queue behind each other.
        let slot = max(now, nextSlot)
        nextSlot = slot.addingTimeInterval(minimumInterval)
        if dailyBudget != nil {
            spent.append((now, cost))
        }
        if slot > now {
            try await clock.sleep(for: slot.timeIntervalSince(now))
        }
    }

    private func prune() {
        let cutoff = clock.now().addingTimeInterval(-Self.window)
        spent.removeAll { $0.time <= cutoff }
    }
}
