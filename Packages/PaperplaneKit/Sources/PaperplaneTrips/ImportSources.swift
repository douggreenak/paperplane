import CoreGraphics
import EventKit
import Foundation
import PDFKit
import PaperplaneCore
import UniformTypeIdentifiers
import Vision

enum ImportError: LocalizedError {
    case unreadable
    case tooLarge
    case calendarDenied

    var errorDescription: String? {
        switch self {
        case .unreadable: "That file couldn't be read."
        case .tooLarge: "That file is too large."
        case .calendarDenied: "Paperplane doesn't have access to your calendars. You can change this in Settings."
        }
    }
}

enum ImportSources {
    static let fileTypes: [UTType] = [
        .commaSeparatedText, .calendarEvent, .image, .pdf,
        UTType(filenameExtension: "pkpass") ?? .data,
    ]

    private static let maximumFileSize = 10_000_000

    static func candidates(fromFile url: URL, airports: AirportDatabase) async throws -> [ImportCandidate] {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= maximumFileSize else { throw ImportError.tooLarge }
        let data = try Data(contentsOf: url)
        let type = UTType(filenameExtension: url.pathExtension.lowercased())

        switch url.pathExtension.lowercased() {
        case "pkpass": return WalletPass.candidates(from: data)
        case "ics": return ICSImporter.candidates(from: try text(data), airports: airports)
        case "csv": return CSVImporter.candidates(from: try text(data))
        case "pdf": return try await boardingPasses(inPDF: data)
        default:
            guard type?.conforms(to: .image) == true else { throw ImportError.unreadable }
            return try await boardingPasses(inImage: data)
        }
    }

    private static func text(_ data: Data) throws -> String {
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            throw ImportError.unreadable
        }
        return text
    }

    static func boardingPasses(inImage data: Data) async throws -> [ImportCandidate] {
        let observations = try await DetectBarcodesRequest().perform(on: data)
        return unique(observations.compactMap(\.payloadString).flatMap { BoardingPass.candidates(from: $0) })
    }

    private static func boardingPasses(inPDF data: Data) async throws -> [ImportCandidate] {
        guard let document = PDFDocument(data: data) else { throw ImportError.unreadable }
        var found: [ImportCandidate] = []
        for index in 0..<min(document.pageCount, 10) {
            guard let page = document.page(at: index), let image = render(page) else { continue }
            let observations = try await DetectBarcodesRequest().perform(on: image)
            found += observations.compactMap(\.payloadString).flatMap { BoardingPass.candidates(from: $0) }
        }
        return unique(found)
    }

    /// The same pass is often printed twice.
    private static func unique(_ candidates: [ImportCandidate]) -> [ImportCandidate] {
        var seen: Set<String> = []
        return candidates.filter {
            seen.insert("\($0.number) \($0.originCode) \($0.day?.timeIntervalSince1970 ?? 0)").inserted
        }
    }

    private static func render(_ page: PDFPage) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let scale = min(3, 3000 / max(bounds.width, bounds.height, 1))
        let width = Int(bounds.width * scale)
        let height = Int(bounds.height * scale)
        guard width > 0, height > 0,
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: context)
        return context.makeImage()
    }

    /// Flights in calendar events from two years ago to a year ahead. Events are only read on this device.
    nonisolated static func calendarCandidates(airports: AirportDatabase, now: Date = .now) async throws
        -> [ImportCandidate]
    {
        let store = EKEventStore()
        guard try await store.requestFullAccessToEvents() else { throw ImportError.calendarDenied }
        let predicate = store.predicateForEvents(
            withStart: now.addingTimeInterval(-730 * 86_400), end: now.addingTimeInterval(365 * 86_400),
            calendars: nil)
        return store.events(matching: predicate).compactMap { event in
            guard !event.isAllDay else { return nil }
            return ICSImporter.candidate(
                title: event.title ?? "", location: event.location ?? "", notes: event.notes ?? "",
                start: .instant(event.startDate), end: .instant(event.endDate), airports: airports)
        }
    }
}
