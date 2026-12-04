import Foundation
import PaperplaneCore

/// Remembers recent snapshots in memory so they can be replayed. Nothing is saved.
public struct TrafficRecorder: Sendable {
    public struct Frame: Sendable {
        public var time: Date
        public var aircraft: [AircraftState]
    }

    public private(set) var frames: [Frame] = []
    private let duration: TimeInterval
    private let limit: Int

    public init(duration: TimeInterval = 30 * 60, limit: Int = 120) {
        self.duration = duration
        self.limit = limit
    }

    public var span: ClosedRange<Date>? {
        guard let first = frames.first, let last = frames.last, last.time > first.time else { return nil }
        return first.time...last.time
    }

    public mutating func record(_ aircraft: [AircraftState], at time: Date) {
        guard time > frames.last?.time ?? .distantPast else { return }
        frames.append(Frame(time: time, aircraft: aircraft))
        frames.removeAll { time.timeIntervalSince($0.time) > duration }
        if frames.count > limit { frames.removeFirst(frames.count - limit) }
    }

    /// Where everything was at `time`, advancing each aircraft from the snapshot before it.
    public func aircraft(at time: Date) -> [AircraftState] {
        guard let frame = frames.last(where: { $0.time <= time }) ?? frames.first else { return [] }
        return frame.aircraft.map { state in
            var moved = state
            moved.coordinate = state.projectedCoordinate(at: time)
            return moved
        }
    }
}
