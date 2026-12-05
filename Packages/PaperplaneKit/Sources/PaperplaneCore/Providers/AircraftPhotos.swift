import Foundation

/// An openly licensed photograph, with what its license asks to be shown alongside.
public struct AircraftPhoto: Hashable, Sendable, Identifiable {
    public var image: URL
    /// The photograph's own page, with the full credit and license.
    public var page: URL
    public var author: String
    public var license: String

    public var id: URL { page }

    public var credit: String { "\(author) · \(license)" }
}

public protocol AircraftPhotoSource: Sendable {
    /// Photographs of this airframe. Empty when there are none.
    func photos(registration: String) async throws -> [AircraftPhoto]
}

/// Wikimedia Commons, which only hosts freely licensed media. Only the registration is sent.
public struct CommonsPhotos: AircraftPhotoSource {
    public static let shared = CommonsPhotos()
    private let client: HTTPClient

    public init(client: HTTPClient? = nil) {
        self.client = client ?? HTTPClient(limiter: RateLimiter(minimumInterval: 1, dailyBudget: 500), cacheTTL: 3600)
    }

    public func photos(registration: String) async throws -> [AircraftPhoto] {
        let tail = registration.trimmingCharacters(in: .whitespaces).uppercased()
        // Anything else in a registration would change the meaning of the search.
        guard tail.count >= 3, tail.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) else {
            return []
        }
        let url = URL(string: "https://commons.wikimedia.org/w/api.php")!.appending(queryItems: [
            URLQueryItem(name: "action", value: "query"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "formatversion", value: "2"),
            URLQueryItem(name: "generator", value: "search"),
            URLQueryItem(name: "gsrnamespace", value: "6"),
            URLQueryItem(name: "gsrlimit", value: "10"),
            URLQueryItem(name: "gsrsearch", value: "\"\(tail)\" filetype:bitmap"),
            URLQueryItem(name: "prop", value: "imageinfo"),
            URLQueryItem(name: "iiprop", value: "url|extmetadata"),
            URLQueryItem(name: "iiurlwidth", value: "800"),
            URLQueryItem(name: "iiextmetadatafilter", value: "Artist|LicenseShortName|Categories"),
        ])
        return try Self.decode(try await client.get(url).body, registration: tail)
    }

    static func decode(_ data: Data, registration: String) throws -> [AircraftPhoto] {
        struct Response: Decodable {
            struct Query: Decodable { var pages: [Page] }
            struct Page: Decodable {
                var title: String
                var index: Int?
                var imageinfo: [Info]?
            }
            struct Info: Decodable {
                var thumburl: URL?
                var descriptionurl: URL?
                var extmetadata: [String: Value]?
            }
            struct Value: Decodable {
                var value: String?
                init(from decoder: any Decoder) throws {
                    // Some fields are numbers; only the text ones are used.
                    let container = try decoder.container(keyedBy: Key.self)
                    value = try? container.decode(String.self, forKey: .value)
                }
                enum Key: CodingKey { case value }
            }
            /// Missing when nothing matched.
            var query: Query?
        }
        let pages = try JSONDecoder().decode(Response.self, from: data).query?.pages ?? []
        return pages.sorted { ($0.index ?? 0) < ($1.index ?? 0) }.compactMap { page in
            guard let info = page.imageinfo?.first, let image = info.thumburl, let link = info.descriptionurl,
                let license = info.extmetadata?["LicenseShortName"]?.value, !license.isEmpty
            else { return nil }
            // The search also matches descriptions that only mention an aircraft, so ask for it by name.
            let named = [page.title, info.extmetadata?["Categories"]?.value ?? ""]
                .contains { mentions($0, registration) }
            guard named else { return nil }
            let author = plainText(info.extmetadata?["Artist"]?.value ?? "")
            return AircraftPhoto(
                image: image, page: link, author: author.isEmpty ? "Unknown author" : author, license: license)
        }
    }

    /// Whether the registration appears as a word of its own.
    static func mentions(_ text: String, _ registration: String) -> Bool {
        let pattern = "(?<![A-Za-z0-9])\(NSRegularExpression.escapedPattern(for: registration))(?![A-Za-z0-9])"
        return text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Credits arrive as HTML.
    static func plainText(_ html: String) -> String {
        var text = html.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        for (entity, character) in [("&amp;", "&"), ("&quot;", "\""), ("&#039;", "'"), ("&nbsp;", " ")] {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
