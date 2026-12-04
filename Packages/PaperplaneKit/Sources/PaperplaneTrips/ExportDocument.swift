import PaperplaneCore
import SwiftUI
import UniformTypeIdentifiers

enum ExportFormat: String, CaseIterable, Identifiable {
    case csv, calendar, kml, pdf

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .csv: "Spreadsheet (CSV)"
        case .calendar: "Calendar (ICS)"
        case .kml: "Map (KML)"
        case .pdf: "Printable log (PDF)"
        }
    }

    var type: UTType {
        switch self {
        case .csv: .commaSeparatedText
        case .calendar: .calendarEvent
        case .kml: UTType(filenameExtension: "kml", conformingTo: .xml) ?? .xml
        case .pdf: .pdf
        }
    }

    func data(_ items: [ExportItem]) -> Data {
        switch self {
        case .csv: Data(Exporter.csv(items).utf8)
        case .calendar: Data(Exporter.iCalendar(items).utf8)
        case .kml: Data(Exporter.kml(items).utf8)
        case .pdf: PDFExporter.pdf(items)
        }
    }
}

struct ExportDocument: FileDocument {
    static let readableContentTypes: [UTType] = ExportFormat.allCases.map(\.type)
    var data: Data
    var type: UTType

    init(data: Data, type: UTType) {
        self.data = data
        self.type = type
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        type = configuration.contentType
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
