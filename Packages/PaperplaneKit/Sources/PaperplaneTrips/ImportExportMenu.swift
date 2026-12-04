import PaperplaneCore
import SwiftData
import SwiftUI

#if os(iOS)
    import AVFoundation
#endif

/// Toolbar menu for bringing flights in and taking them out.
struct ImportExportMenu: ViewModifier {
    @Query(sort: \FollowedFlight.departure) private var records: [FollowedFlight]
    let services: FlightServices

    @State private var picksFile = false
    @State private var scans = false
    @State private var found: Found?
    @State private var export: ExportDocument?
    @State private var isExporting = false
    @State private var isWorking = false
    @State private var failure: String?

    private struct Found: Identifiable {
        let id = UUID()
        var candidates: [ImportCandidate]
    }

    func body(content: Content) -> some View {
        content
            .toolbar {
                ToolbarItem {
                    Menu("Import and export", systemImage: "square.and.arrow.up.on.square") {
                        Section("Import") {
                            Button("From a File", systemImage: "doc") { picksFile = true }
                            Button("From Calendar", systemImage: "calendar") { importCalendar() }
                            #if os(iOS)
                                if BoardingPassScanner.isSupported {
                                    Button("Scan Boarding Pass", systemImage: "barcode.viewfinder") { scans = true }
                                }
                            #endif
                        }
                        Section("Export all flights") {
                            ForEach(ExportFormat.allCases) { format in
                                Button(format.title) { start(format) }
                                    .disabled(records.isEmpty)
                            }
                        }
                    }
                    .disabled(isWorking)
                }
            }
            .fileImporter(isPresented: $picksFile, allowedContentTypes: ImportSources.fileTypes) { result in
                run {
                    try await ImportSources.candidates(fromFile: result.get(), airports: services.airports)
                }
            }
            .fileExporter(
                isPresented: $isExporting, document: export, contentType: export?.type ?? .plainText,
                defaultFilename: "Paperplane flights"
            ) { result in
                if case .failure(let error) = result { failure = error.localizedDescription }
            }
            .sheet(item: $found) { found in
                ImportView(candidates: found.candidates, services: services)
            }
            #if os(iOS)
                .sheet(isPresented: $scans) { scanner }
            #endif
            .alert(
                "Import and export", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
            ) {
            } message: {
                Text(failure ?? "")
            }
    }

    #if os(iOS)
        private var scanner: some View {
            NavigationStack {
                Group {
                    if BoardingPassScanner.isAvailable {
                        BoardingPassScanner { message in
                            let candidates = BoardingPass.candidates(from: message)
                            guard scans, !candidates.isEmpty else { return }
                            scans = false
                            // Let the camera sheet leave before showing the next one.
                            run {
                                try await Task.sleep(for: .milliseconds(600))
                                return candidates
                            }
                        }
                        .ignoresSafeArea()
                    } else {
                        ContentUnavailableView(
                            "Camera Unavailable", systemImage: "camera",
                            description: Text("Allow camera access in Settings, or import a photo of the pass."))
                    }
                }
                .navigationTitle("Scan Boarding Pass")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { scans = false }
                    }
                }
                .task { await requestCamera() }
            }
        }

        private func requestCamera() async {
            _ = await AVCaptureDevice.requestAccess(for: .video)
        }
    #endif

    private func importCalendar() {
        run { try await ImportSources.calendarCandidates(airports: services.airports) }
    }

    private func run(_ work: @escaping () async throws -> [ImportCandidate]) {
        isWorking = true
        Task {
            defer { isWorking = false }
            do {
                found = Found(candidates: try await work())
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func start(_ format: ExportFormat) {
        let items = records.compactMap { record in
            (try? record.flight()).map { ExportItem(flight: $0, notes: record.notes) }
        }
        export = ExportDocument(data: format.data(items), type: format.type)
        isExporting = true
    }
}
