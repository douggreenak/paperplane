import Foundation
import PaperplaneCore

/// Recorded positions, as files of one JSON value per line: area traffic by the hour, and each followed flight's path.
public actor History {
    static let framesPerAnswer = 120
    public static let longestQuery: TimeInterval = 48 * 3600
    static let flightDays = 400
    /// Area traffic older than this is thinned, which keeps a week of it small.
    static let fullDetail: TimeInterval = 86_400
    static let thinnedInterval: TimeInterval = 900
    private var compacted: Set<Int> = []

    private let traffic: URL
    private let flights: URL
    private let retention: TimeInterval
    private let limit: Int

    public init(directory: URL, days: Int, limit: Int) throws {
        let base = directory.appending(path: "history", directoryHint: .isDirectory)
        traffic = base.appending(path: "traffic", directoryHint: .isDirectory)
        flights = base.appending(path: "flights", directoryHint: .isDirectory)
        retention = TimeInterval(days) * 86_400
        self.limit = limit
        for folder in [traffic, flights] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    private static func hour(_ time: Date) -> Int { Int((time.timeIntervalSince1970 / 3600).rounded(.down)) }

    private func append<Value: Encodable>(_ value: Value, to file: URL) throws {
        var line = try ServerAPI.encoder().encode(value)
        line.append(0x0A)
        if let handle = try? FileHandle(forWritingTo: file) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        } else {
            try line.write(to: file)
        }
    }

    /// A line cut short by a crash is passed over.
    private func lines<Value: Decodable>(_ file: URL, as type: Value.Type) -> [Value] {
        guard let data = try? Data(contentsOf: file) else { return [] }
        let decoder = ServerAPI.decoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(Value.self, from: Data($0)) }
    }

    public func record(_ frame: HistoryFrame) throws {
        try append(frame, to: traffic.appending(path: "\(Self.hour(frame.time)).jsonl"))
    }

    public func frames(from: Date, to: Date, in region: BoundingBox) -> HistoryPage {
        guard from <= to, to.timeIntervalSince(from) <= Self.longestQuery else {
            return HistoryPage(frames: [], isSampled: false)
        }
        var found: [HistoryFrame] = []
        for hour in Self.hour(from)...Self.hour(to) {
            found += lines(traffic.appending(path: "\(hour).jsonl"), as: HistoryFrame.self)
                .filter { $0.time >= from && $0.time <= to }
        }
        found.sort { $0.time < $1.time }
        let isSampled = found.count > Self.framesPerAnswer
        if isSampled {
            let step = Double(found.count - 1) / Double(Self.framesPerAnswer - 1)
            found = (0..<Self.framesPerAnswer).map { found[Int((Double($0) * step).rounded())] }
        }
        for index in found.indices {
            found[index].aircraft.removeAll { !region.contains($0.coordinate) }
        }
        return HistoryPage(frames: found, isSampled: isSampled)
    }

    private func path(_ id: UUID) -> URL { flights.appending(path: "\(id.uuidString).jsonl") }

    public func record(_ state: AircraftState, flight id: UUID) throws {
        if let last = track(flight: id).points.last, state.positionTime <= last.time.addingTimeInterval(1) { return }
        try append(
            TrackPoint(
                time: state.positionTime, coordinate: state.coordinate, altitude: state.altitude,
                groundSpeed: state.groundSpeed),
            to: path(id))
    }

    public func track(flight id: UUID) -> TrackHistory {
        TrackHistory(points: lines(path(id), as: TrackPoint.self))
    }

    public func forget(flight id: UUID) {
        try? FileManager.default.removeItem(at: path(id))
    }

    private func files(_ folder: URL) -> [(url: URL, size: Int, changed: Date)] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)))
        return (found ?? []).compactMap { url in
            guard let values = try? url.resourceValues(forKeys: keys), let size = values.fileSize,
                let changed = values.contentModificationDate
            else { return nil }
            return (url, size, changed)
        }
    }

    public func size() -> Int {
        (files(traffic) + files(flights)).reduce(0) { $0 + $1.size }
    }

    /// Keeps one frame in each quarter hour of an old hour's traffic.
    private func compact(_ file: URL) throws {
        var slots: Set<Int> = []
        let frames = lines(file, as: HistoryFrame.self)
        let kept = frames.filter {
            slots.insert(Int($0.time.timeIntervalSince1970 / Self.thinnedInterval)).inserted
        }
        guard kept.count < frames.count else { return }
        let encoder = ServerAPI.encoder()
        var data = Data()
        for frame in kept {
            data += try encoder.encode(frame)
            data.append(0x0A)
        }
        try data.write(to: file, options: .atomic)
    }

    /// Removes what is past its keeping time, thins what is more than a day old, then removes the oldest traffic while
    /// over the size limit.
    public func prune(now: Date) {
        let manager = FileManager.default
        let oldest = Self.hour(now.addingTimeInterval(-retention))
        let detailed = Self.hour(now.addingTimeInterval(-Self.fullDetail))
        var kept: [(hour: Int, url: URL, size: Int)] = []
        for file in files(traffic) {
            guard let hour = Int(file.url.deletingPathExtension().lastPathComponent) else { continue }
            if hour < oldest {
                try? manager.removeItem(at: file.url)
                continue
            }
            // An hour is only thinned once; failing, it is left whole and tried again.
            if hour < detailed && !compacted.contains(hour) && (try? compact(file.url)) != nil {
                compacted.insert(hour)
            }
            let size = (try? file.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? file.size
            kept.append((hour, file.url, size))
        }
        for file in files(flights) where now.timeIntervalSince(file.changed) > TimeInterval(Self.flightDays) * 86_400 {
            try? manager.removeItem(at: file.url)
        }
        var total = size()
        for file in kept.sorted(by: { $0.hour < $1.hour }) where total > limit {
            try? manager.removeItem(at: file.url)
            total -= file.size
        }
    }
}
