import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import PDFKit
import PaperplaneCore
import Testing

@testable import PaperplaneTrips

struct BarcodeImportTests {
    private let pass = "M1TEST/PASSENGER      EABC123 ANCSEAAS 0065 344Y012C0001 100"

    private func image() throws -> CGImage {
        let filter = CIFilter.aztecCodeGenerator()
        filter.message = Data(pass.utf8)
        let code = try #require(filter.outputImage).transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let padded = code.composited(over: CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -40, dy: -40)))
        return try #require(CIContext().createCGImage(padded, from: padded.extent))
    }

    private func write(_ data: Data, extension ext: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).\(ext)")
        try data.write(to: url)
        return url
    }

    @Test func readsABoardingPassFromAnImage() async throws {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try image(), nil)
        #expect(CGImageDestinationFinalize(destination))
        let url = try write(data as Data, extension: "png")
        defer { try? FileManager.default.removeItem(at: url) }
        let found = try await ImportSources.candidates(fromFile: url, airports: .bundled)
        #expect(found.map(\.number) == ["AS65"])
    }

    @Test func readsABoardingPassFromAPDF() async throws {
        let picture = try image()
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 400, height: 400)
        let consumer = try #require(CGDataConsumer(data: data))
        let context = try #require(CGContext(consumer: consumer, mediaBox: &box, nil))
        context.beginPDFPage(nil)
        context.draw(picture, in: CGRect(x: 80, y: 80, width: 240, height: 240))
        context.endPDFPage()
        context.closePDF()
        let url = try write(data as Data, extension: "pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let found = try await ImportSources.candidates(fromFile: url, airports: .bundled)
        #expect(found.map(\.number) == ["AS65"])
    }

    @Test func rejectsUnknownFiles() async throws {
        let url = try write(Data([1, 2, 3]), extension: "bin")
        defer { try? FileManager.default.removeItem(at: url) }
        await #expect(throws: ImportError.self) {
            try await ImportSources.candidates(fromFile: url, airports: .bundled)
        }
    }
}
