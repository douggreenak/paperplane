import Foundation
import PaperplaneCore

/// Everything is set with environment variables, which suits both a shell and a container.
public struct Configuration: Sendable {
    public var dataDirectory: URL
    public var host: String
    public var port: Int
    /// Nil to use the one kept in the data directory, creating it the first time.
    public var token: String?
    /// The area whose traffic is recorded for playback. Nothing is recorded without one.
    public var recordRegion: BoundingBox?
    public var recordInterval: TimeInterval
    public var historyDays: Int
    public var historyLimit: Int
    /// The `aircraft.json` of the owner's own receiver, preferred over the public feeds.
    public var receiverURL: URL?
    /// Told when checks keep failing, and when they work again.
    public var alertURL: URL?

    public struct Invalid: Error, CustomStringConvertible {
        public var description: String
    }

    public static let minimumTokenLength = 16

    public init(environment: [String: String]) throws {
        func number(_ key: String, default value: Int, in range: ClosedRange<Int>) throws -> Int {
            guard let raw = environment[key], !raw.isEmpty else { return value }
            guard let parsed = Int(raw), range.contains(parsed) else {
                throw Invalid(description: "\(key) must be a number from \(range.lowerBound) to \(range.upperBound)")
            }
            return parsed
        }
        dataDirectory = URL(fileURLWithPath: environment["PAPERPLANE_DATA"] ?? "data", isDirectory: true)
        host = environment["PAPERPLANE_HOST"] ?? "127.0.0.1"
        port = try number("PAPERPLANE_PORT", default: 8787, in: 1...65535)
        if let raw = environment["PAPERPLANE_TOKEN"], !raw.isEmpty {
            guard raw.count >= Self.minimumTokenLength else {
                throw Invalid(description: "PAPERPLANE_TOKEN needs at least \(Self.minimumTokenLength) characters")
            }
            token = raw
        }
        if let raw = environment["PAPERPLANE_RECORD"], !raw.isEmpty {
            let parts = raw.split(separator: ",").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            guard parts.count == 4, (-90...90).contains(parts[0]), (-90...90).contains(parts[2]), parts[0] < parts[2],
                (-180...180).contains(parts[1]), (-180...180).contains(parts[3])
            else { throw Invalid(description: "PAPERPLANE_RECORD must be south,west,north,east in degrees") }
            recordRegion = BoundingBox(south: parts[0], west: parts[1], north: parts[2], east: parts[3])
        }
        // Faster than once a minute would spend the free feeds' daily allowance.
        recordInterval = TimeInterval(try number("PAPERPLANE_RECORD_SECONDS", default: 300, in: 60...3600))
        historyDays = try number("PAPERPLANE_HISTORY_DAYS", default: 7, in: 1...365)
        historyLimit = try number("PAPERPLANE_HISTORY_MB", default: 500, in: 1...100_000) * 1_000_000
        if let raw = environment["PAPERPLANE_RECEIVER"], !raw.isEmpty {
            guard let url = LocalReceiverProvider.url(from: raw) else {
                throw Invalid(description: "PAPERPLANE_RECEIVER must be a receiver's host or aircraft.json address")
            }
            receiverURL = url
        }
        if let raw = environment["PAPERPLANE_ALERT_URL"], !raw.isEmpty {
            guard let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased()), url.host() != nil
            else { throw Invalid(description: "PAPERPLANE_ALERT_URL must be an http or https address") }
            alertURL = url
        }
    }
}
