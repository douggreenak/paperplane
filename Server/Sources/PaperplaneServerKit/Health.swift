import Foundation
import PaperplaneCore

#if canImport(FoundationNetworking)
    import FoundationNetworking
#endif

/// Writes to standard error, which isn't held back when a container collects it.
enum Log {
    static func write(_ message: String) {
        let time = Date.now.formatted(Date.ISO8601FormatStyle())
        FileHandle.standardError.write(Data("\(time) \(message)\n".utf8))
    }
}

/// Decides when trouble has lasted long enough to be worth telling someone, and when it is over.
struct Health: Sendable {
    /// A single failed request is ordinary with free feeds.
    static let patience: TimeInterval = 900

    private(set) var failingSince: Date?
    private var wasReported = false

    /// Takes the outcome of a round that tried something. Returns what to send as an alert, if anything.
    mutating func note(problem: String?, now: Date) -> String? {
        guard let problem else {
            if failingSince != nil { Log.write("Working again") }
            let message = wasReported ? "Paperplane server is working again." : nil
            failingSince = nil
            wasReported = false
            return message
        }
        guard let since = failingSince else {
            Log.write("Failing: \(problem)")
            failingSince = now
            return nil
        }
        guard !wasReported, now.timeIntervalSince(since) >= Self.patience else { return nil }
        wasReported = true
        return "Paperplane server has been failing for \(Int(now.timeIntervalSince(since) / 60)) minutes. \(problem)"
    }
}

/// Posts alerts as `{"text": …}`, which chat webhooks and most notification relays accept.
public struct AlertWebhook: Sendable {
    private let url: URL
    private let transport: any HTTPTransport

    public init(url: URL, transport: any HTTPTransport = URLSessionTransport()) {
        self.url = url
        self.transport = transport
    }

    func send(_ message: String) async {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Paperplane", forHTTPHeaderField: "User-Agent")
        do {
            request.httpBody = try JSONEncoder().encode(["text": message])
            let response = try await transport.send(request)
            if !(200..<300).contains(response.status) { Log.write("The alert address answered \(response.status)") }
        } catch {
            // The address may hold a secret, and so might an error naming it.
            Log.write("The alert couldn't be sent")
        }
    }
}
