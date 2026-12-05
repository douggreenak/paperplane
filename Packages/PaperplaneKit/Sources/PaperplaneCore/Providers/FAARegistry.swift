import Foundation

/// The United States civil registry's record of one airframe.
public struct RegistryEntry: Hashable, Sendable {
    public var registration: String
    public var serialNumber: String?
    public var manufacturer: String?
    public var model: String?
    public var yearBuilt: Int?
    public var kind: String?
    public var engine: String?
    public var status: String?
    public var owner: String?
    /// As written by the registry, month first.
    public var certificateIssued: String?
    /// The public page this came from.
    public var page: URL

    /// Whole years since the year it was built.
    public func age(in year: Int) -> Int? {
        yearBuilt.flatMap { year >= $0 ? year - $0 : nil }
    }
}

public protocol RegistrySource: Sendable {
    /// Nil when the registry has no aircraft under this tail number, or doesn't cover its country.
    func entry(registration: String) async throws -> RegistryEntry?
}

/// The FAA's public aircraft inquiry, one page for each tail number someone looks at. Only the number is sent. The
/// owner's address is on the page too and is deliberately not read.
public struct FAARegistry: RegistrySource {
    public static let shared = FAARegistry()
    private let client: HTTPClient

    public init(client: HTTPClient? = nil) {
        self.client =
            client ?? HTTPClient(limiter: RateLimiter(minimumInterval: 2, dailyBudget: 200), cacheTTL: 86400)
    }

    /// The tail number when it is a United States one.
    public static func nNumber(_ raw: String) -> String? {
        let tail = raw.trimmingCharacters(in: .whitespaces).uppercased()
        // One to five characters after the N, starting with a digit, with at most two letters at the end.
        guard tail.wholeMatch(of: /N[1-9][0-9]{0,4}|N[1-9][0-9]{0,3}[A-HJ-NP-Z]|N[1-9][0-9]{0,2}[A-HJ-NP-Z]{2}/) != nil
        else { return nil }
        return tail
    }

    static func page(for tail: String) -> URL {
        URL(string: "https://registry.faa.gov/AircraftInquiry/Search/NNumberResult")!
            .appending(queryItems: [.init(name: "nNumberTxt", value: String(tail.dropFirst()))])
    }

    public func entry(registration: String) async throws -> RegistryEntry? {
        guard let tail = Self.nNumber(registration) else { return nil }
        let body = try await client.get(Self.page(for: tail)).body
        return try Self.decode(String(decoding: body, as: UTF8.self), registration: tail)
    }

    /// The page is a set of titled tables whose cells are labelled.
    static func decode(_ html: String, registration: String) throws -> RegistryEntry? {
        // Anything else, such as an error page, mustn't be taken to mean there's no such aircraft.
        guard html.contains("N-Number Entered") else { throw HTTPError.invalidResponse }
        var tables: [String: [String: String]] = [:]
        for part in html.components(separatedBy: "<table").dropFirst() {
            var cells: [String: String] = [:]
            for match in part.matches(of: /<td data-label="([^"]+)"[^>]*>([^<]*)<\/td>/) {
                let value = text(match.2)
                if !value.isEmpty && value != "None" && cells[String(match.1)] == nil {
                    cells[String(match.1)] = value
                }
            }
            // A table can have several captions: the number asked about, a title, an empty one for warnings.
            for caption in part.matches(of: /<caption[^>]*>([^<]*)<\/caption>/) {
                let title = text(caption.1)
                if !title.isEmpty && tables[title] == nil { tables[title] = cells }
            }
        }
        // Reserved and deregistered numbers have other tables.
        guard let aircraft = tables["Aircraft Description"] else { return nil }
        return RegistryEntry(
            registration: registration,
            serialNumber: aircraft["Serial Number"],
            manufacturer: aircraft["Manufacturer Name"],
            model: aircraft["Model"],
            yearBuilt: aircraft["Mfr Year"].flatMap(Int.init),
            kind: aircraft["Aircraft Type"],
            engine: aircraft["Engine Type"],
            status: aircraft["Status"],
            owner: tables["Registered Owner"]?["Name"],
            certificateIssued: aircraft["Certificate Issue Date"],
            page: page(for: registration))
    }

    private static func text(_ raw: Substring) -> String {
        var value = String(raw)
        for (entity, plain) in [("&#39;", "'"), ("&#x27;", "'"), ("&quot;", "\""), ("&nbsp;", " "), ("&amp;", "&")] {
            value = value.replacingOccurrences(of: entity, with: plain)
        }
        return value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

public struct MockRegistry: RegistrySource {
    public init() {}

    public func entry(registration: String) async throws -> RegistryEntry? {
        guard registration.uppercased() == "N100PP" else { return nil }
        return RegistryEntry(
            registration: "N100PP", serialNumber: "00000", manufacturer: "Boeing", model: "737-800", yearBuilt: 2010,
            owner: "Paperplane Air", page: FAARegistry.page(for: "N100PP"))
    }
}
