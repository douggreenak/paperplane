import PaperplaneCore
import SwiftUI
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case csv, calendar, kml

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .csv: "Spreadsheet (CSV)"
        case .calendar: "Calendar (ICS)"
        case .kml: "Map (KML)"
        }
    }

    var type: UTType {
        switch self {
        case .csv: .commaSeparatedText
        case .calendar: .calendarEvent
        case .kml: UTType(filenameExtension: "kml", conformingTo: .xml) ?? .xml
        }
    }

    func text(_ items: [ExportItem]) -> String {
        switch self {
        case .csv: Exporter.csv(items)
        case .calendar: Exporter.iCalendar(items)
        case .kml: Exporter.kml(items)
        }
    }
}

struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = ExportFormat.allCases.map(\.type)
    var text: String
    var type: UTType

    init(text: String, type: UTType) {
        self.text = text
        self.type = type
    }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
        type = configuration.contentType
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
