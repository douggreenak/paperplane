import Foundation

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// aviationweather.gov for weather and nasstatus.faa.gov for US delays. Both are free US government services.
public struct PublicAirportInfo: AirportInfoSource {
    private let weather: HTTPClient
    private let status: HTTPClient

    public init(weather: HTTPClient? = nil, status: HTTPClient? = nil) {
        self.weather = weather ?? HTTPClient(limiter: RateLimiter(minimumInterval: 1), cacheTTL: 300)
        self.status = status ?? HTTPClient(limiter: RateLimiter(minimumInterval: 1), cacheTTL: 120)
    }

    public func metar(icao: String) async throws -> Metar? {
        guard let url = Self.url("metar", icao) else { return nil }
        return try Self.decodeMetar(try await weather.get(url).body)
    }

    public func taf(icao: String) async throws -> Taf? {
        guard let url = Self.url("taf", icao) else { return nil }
        return try Self.decodeTaf(try await weather.get(url).body)
    }

    public func notices(iata: String) async throws -> [AirportNotice] {
        let url = URL(string: "https://nasstatus.faa.gov/api/airport-status-information")!
        let all = try FAAStatusParser.parse(try await status.get(url).body)
        return all.filter { $0.airport == iata.uppercased() }
    }

    private static func url(_ product: String, _ icao: String) -> URL? {
        let id = icao.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
        guard id.count == 4 else { return nil }
        return URL(string: "https://aviationweather.gov/api/data/\(product)")!
            .appending(queryItems: [URLQueryItem(name: "ids", value: id), URLQueryItem(name: "format", value: "json")])
    }

    static func decodeMetar(_ data: Data) throws -> Metar? {
        // An unknown station answers 204 with no body.
        guard !data.isEmpty else { return nil }
        return try JSONDecoder().decode([MetarBody].self, from: data).first?.model
    }

    static func decodeTaf(_ data: Data) throws -> Taf? {
        guard !data.isEmpty else { return nil }
        return try JSONDecoder().decode([TafBody].self, from: data).first?.model
    }

    /// The API sends some fields as either a number or a string, such as `10+` or `VRB`.
    private struct Loose: Decodable {
        var text: String
        var number: Double?

        init(from decoder: any Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let value = try? c.decode(Double.self) {
                number = value
                text = value == value.rounded() ? String(Int(value)) : String(value)
            } else {
                text = try c.decode(String.self)
                number = Double(text)
            }
        }
    }

    private struct Cloud: Decodable {
        var cover: String
        var base: Double?
        var model: CloudLayer { CloudLayer(cover: cover, base: base.map { $0 * UnitConversion.metersPerFoot }) }
    }

    private static func wind(_ direction: Loose?, _ speed: Double?, _ gust: Double?) -> Wind? {
        speed.map {
            Wind(
                direction: direction?.number.map { Int($0) },
                speed: $0 * UnitConversion.metersPerSecondPerKnot,
                gust: gust.map { $0 * UnitConversion.metersPerSecondPerKnot }
            )
        }
    }

    private struct MetarBody: Decodable {
        var obsTime: TimeInterval
        var rawOb: String
        var temp: Double?
        var dewp: Double?
        var wdir: Loose?
        var wspd: Double?
        var wgst: Double?
        var visib: Loose?
        var altim: Double?
        var clouds: [Cloud]?
        var fltCat: String?

        var model: Metar {
            Metar(
                observed: Date(timeIntervalSince1970: obsTime),
                raw: rawOb,
                temperature: temp,
                dewPoint: dewp,
                wind: PublicAirportInfo.wind(wdir, wspd, wgst),
                visibility: visib?.text,
                pressure: altim,
                clouds: (clouds ?? []).map(\.model),
                category: fltCat.flatMap(FlightCategory.init(rawValue:))
            )
        }
    }

    private struct TafBody: Decodable {
        struct Period: Decodable {
            var timeFrom: TimeInterval
            var timeTo: TimeInterval
            var fcstChange: String?
            var probability: Int?
            var wdir: Loose?
            var wspd: Double?
            var wgst: Double?
            var visib: Loose?
            var wxString: String?
            var clouds: [Cloud]?
        }
        var issueTime: String?
        var rawTAF: String
        var fcsts: [Period]?

        var model: Taf {
            Taf(
                issued: issueTime.flatMap {
                    try? Date($0, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))
                },
                raw: rawTAF,
                periods: (fcsts ?? []).map {
                    ForecastPeriod(
                        from: Date(timeIntervalSince1970: $0.timeFrom),
                        to: Date(timeIntervalSince1970: $0.timeTo),
                        change: $0.fcstChange,
                        probability: $0.probability,
                        wind: PublicAirportInfo.wind($0.wdir, $0.wspd, $0.wgst),
                        visibility: $0.visib?.text,
                        weather: $0.wxString,
                        clouds: ($0.clouds ?? []).map(\.model)
                    )
                }
            )
        }
    }
}

/// Reads the FAA's airport status XML. Each group has its own layout, so this treats any element holding an
/// `ARPT` child as one notice and keeps its other fields as labelled text.
enum FAAStatusParser {
    private final class Node {
        let name: String
        let attributes: [String: String]
        var text = ""
        var children: [Node] = []

        init(name: String, attributes: [String: String] = [:]) {
            self.name = name
            self.attributes = attributes
        }

        func child(_ name: String) -> Node? { children.first { $0.name == name } }
        var value: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    }

    private final class Builder: NSObject, XMLParserDelegate {
        let root = Node(name: "")
        private lazy var stack = [root]

        func parser(
            _ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
            attributes: [String: String]
        ) {
            let node = Node(name: name, attributes: attributes)
            stack.last?.children.append(node)
            stack.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            stack.removeLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.text += string
        }
    }

    static func parse(_ data: Data) throws -> [AirportNotice] {
        let builder = Builder()
        let parser = XMLParser(data: data)
        parser.delegate = builder
        guard parser.parse(), let document = builder.root.child("AIRPORT_STATUS_INFORMATION") else {
            throw HTTPError.invalidResponse
        }
        return document.children.filter { $0.name == "Delay_type" }.flatMap { group in
            let title = group.child("Name")?.value ?? ""
            return notices(in: group, title: title)
        }
    }

    private static func notices(in node: Node, title: String) -> [AirportNotice] {
        guard let airport = node.child("ARPT")?.value else {
            return node.children.flatMap { notices(in: $0, title: title) }
        }
        var details: [AirportNotice.Detail] = []
        for field in node.children where field.name != "ARPT" {
            append(field, prefix: field.attributes["Type"], to: &details)
        }
        return [AirportNotice(airport: airport, kind: kind(title), title: title, details: details)]
    }

    private static func append(_ node: Node, prefix: String?, to details: inout [AirportNotice.Detail]) {
        if node.children.isEmpty {
            guard !node.value.isEmpty else { return }
            let name = node.name.replacingOccurrences(of: "_", with: " ")
            let label = [prefix, name].compactMap { $0 }.joined(separator: " ")
            details.append(AirportNotice.Detail(label: label, value: node.value))
        } else {
            for child in node.children {
                append(child, prefix: prefix, to: &details)
            }
        }
    }

    private static func kind(_ title: String) -> AirportNotice.Kind {
        let title = title.lowercased()
        if title.contains("ground stop") { return .groundStop }
        if title.contains("ground delay") { return .groundDelay }
        if title.contains("closure") { return .closure }
        if title.contains("delay") { return .delay }
        return .other
    }
}

/// Fixed weather and notices for demo mode and tests.
public struct MockAirportInfo: AirportInfoSource {
    public init() {}

    public func metar(icao: String) async throws -> Metar? {
        Metar(
            observed: .now.addingTimeInterval(-600), raw: "\(icao) 041553Z 17006KT 10SM BKN027 OVC040 02/00 A2929",
            temperature: 2, dewPoint: 0, wind: Wind(direction: 170, speed: 3.1, gust: nil), visibility: "10+",
            pressure: 992, clouds: [CloudLayer(cover: "BKN", base: 823), CloudLayer(cover: "OVC", base: 1219)],
            category: .mvfr)
    }

    public func taf(icao: String) async throws -> Taf? {
        Taf(
            issued: .now.addingTimeInterval(-3600), raw: "TAF \(icao) 041134Z 0412/0518 16010G17KT P6SM -SHSN BKN015",
            periods: [
                ForecastPeriod(
                    from: .now, to: .now.addingTimeInterval(7200), change: nil, probability: nil,
                    wind: Wind(direction: 160, speed: 5.1, gust: 8.7), visibility: "6+", weather: "-SHSN",
                    clouds: [CloudLayer(cover: "BKN", base: 457)])
            ])
    }

    public func notices(iata: String) async throws -> [AirportNotice] {
        [
            AirportNotice(
                airport: iata, kind: .delay, title: "General Arrival/Departure Delay Info",
                details: [
                    .init(label: "Reason", value: "Low ceilings"), .init(label: "Departure Min", value: "16 minutes"),
                    .init(label: "Departure Max", value: "30 minutes"),
                ])
        ]
    }
}
