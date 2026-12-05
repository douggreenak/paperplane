// PDF export needs Apple's text drawing.
#if canImport(CoreText)
    import CoreGraphics
    import CoreText
    import Foundation

    /// A printable flight log. Drawn with Core Text so it works the same on every platform.
    public enum PDFExporter {
        /// A4 in points.
        static let page = CGRect(x: 0, y: 0, width: 595, height: 842)
        static let rowsPerPage = 22

        public static func pdf(_ items: [ExportItem]) -> Data {
            let data = NSMutableData()
            var box = page
            guard let consumer = CGDataConsumer(data: data),
                let context = CGContext(consumer: consumer, mediaBox: &box, nil)
            else { return Data() }
            let ordered = items.sorted {
                ($0.flight.departureTime ?? .distantPast) < ($1.flight.departureTime ?? .distantPast)
            }
            let pages = stride(from: 0, to: max(ordered.count, 1), by: rowsPerPage)
                .map { Array(ordered.dropFirst($0).prefix(rowsPerPage)) }
            for (number, rows) in pages.enumerated() {
                context.beginPDFPage(nil)
                var y = page.height - 48
                draw("Flight log", at: CGPoint(x: 40, y: y), size: 18, bold: true, in: context)
                draw("Page \(number + 1) of \(pages.count)", at: CGPoint(x: 480, y: y), size: 9, in: context)
                y -= 34
                for item in rows {
                    let f = item.flight
                    draw(
                        "\(date(f.departureTime, at: f.origin.airport))   \(f.number)   "
                            + "\(f.origin.airport.code) – \(f.destination.airport.code)"
                            + (f.status == .cancelled ? "   Cancelled" : ""),
                        at: CGPoint(x: 40, y: y), size: 11, bold: true, in: context)
                    let kilometers = Int((f.distance / 1000).rounded()).formatted()
                    let details = [
                        time(f.departureTime, at: f.origin.airport) + " – "
                            + time(f.arrivalTime, at: f.destination.airport),
                        "\(kilometers) km", f.registration, f.booking?.seat.map { "Seat \($0)" },
                        f.booking?.cabin?.title,
                    ].compactMap { $0 }.joined(separator: "  ·  ")
                    draw(details, at: CGPoint(x: 40, y: y - 14), size: 9, in: context)
                    y -= 34
                }
                context.endPDFPage()
            }
            context.closePDF()
            return data as Data
        }

        private static func date(_ date: Date?, at airport: Airport) -> String {
            guard let date else { return "" }
            var style = Date.FormatStyle.dateTime.year().month().day()
            style.timeZone = airport.timeZone ?? WallClock.utc
            return date.formatted(style)
        }

        private static func time(_ date: Date?, at airport: Airport) -> String {
            guard let date else { return "?" }
            var style = Date.FormatStyle.dateTime.hour().minute().timeZone()
            style.timeZone = airport.timeZone ?? WallClock.utc
            return date.formatted(style)
        }

        private static func draw(
            _ text: String, at point: CGPoint, size: CGFloat, bold: Bool = false, in context: CGContext
        ) {
            let font = CTFontCreateWithName((bold ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
            let attributes = [kCTFontAttributeName: font] as CFDictionary
            guard let string = CFAttributedStringCreate(nil, text as CFString, attributes) else { return }
            context.textPosition = point
            CTLineDraw(CTLineCreateWithAttributedString(string), context)
        }
    }
#endif
