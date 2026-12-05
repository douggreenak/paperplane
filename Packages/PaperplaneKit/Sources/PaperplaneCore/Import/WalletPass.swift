// Wallet passes are only read on Apple platforms.
#if canImport(Compression)
    import Compression
    import Foundation

    /// A reader for the small zip archives used by Wallet passes. Stored and deflated entries only.
    enum ZipReader {
        static let maximumEntrySize = 5_000_000

        static func entry(named name: String, in data: Data) -> Data? {
            let bytes = [UInt8](data)
            func u16(_ at: Int) -> Int? {
                at >= 0 && at + 2 <= bytes.count ? Int(bytes[at]) | Int(bytes[at + 1]) << 8 : nil
            }
            func u32(_ at: Int) -> Int? {
                guard let low = u16(at), let high = u16(at + 2) else { return nil }
                return low | high << 16
            }
            // The end-of-central-directory record sits at the end, followed only by an optional comment.
            guard bytes.count >= 22 else { return nil }
            var end = bytes.count - 22
            while end >= 0 && u32(end) != 0x0605_4b50 { end -= 1 }
            guard end >= 0, let count = u16(end + 10), var position = u32(end + 16) else { return nil }
            for _ in 0..<count {
                guard u32(position) == 0x0201_4b50, let method = u16(position + 10), let packed = u32(position + 20),
                    let size = u32(position + 24), let nameLength = u16(position + 28), let extra = u16(position + 30),
                    let comment = u16(position + 32), let local = u32(position + 42),
                    position + 46 + nameLength <= bytes.count
                else { return nil }
                if String(decoding: bytes[(position + 46)..<(position + 46 + nameLength)], as: UTF8.self) == name {
                    guard u32(local) == 0x0403_4b50, let localName = u16(local + 26), let localExtra = u16(local + 28),
                        size <= maximumEntrySize
                    else { return nil }
                    let start = local + 30 + localName + localExtra
                    guard start + packed <= bytes.count else { return nil }
                    let body = Array(bytes[start..<start + packed])
                    switch method {
                    case 0: return Data(body)
                    case 8: return inflate(body, size: size)
                    default: return nil
                    }
                }
                position += 46 + nameLength + extra + comment
            }
            return nil
        }

        private static func inflate(_ input: [UInt8], size: Int) -> Data? {
            guard size > 0 else { return Data() }
            var output = [UInt8](repeating: 0, count: size)
            let written = compression_decode_buffer(&output, size, input, input.count, nil, COMPRESSION_ZLIB)
            return written == size ? Data(output) : nil
        }
    }

    /// Boarding passes saved from Wallet (`.pkpass`).
    public enum WalletPass {
        private struct Pass: Decodable {
            struct Barcode: Decodable { var message: String }
            var barcode: Barcode?
            var barcodes: [Barcode]?
            var relevantDate: String?
        }

        public static func candidates(from data: Data, now: Date = .now) -> [ImportCandidate] {
            guard let json = ZipReader.entry(named: "pass.json", in: data),
                let pass = try? JSONDecoder().decode(Pass.self, from: json)
            else { return [] }
            let relevant = pass.relevantDate.flatMap { try? Date($0, strategy: .iso8601) }
            let messages = (pass.barcodes ?? []) + [pass.barcode].compactMap { $0 }
            for message in messages.map(\.message) {
                var found = BoardingPass.candidates(from: message, now: relevant ?? now)
                if found.isEmpty { continue }
                // Airlines usually set the relevant date to the first departure.
                if let relevant { found[0].departure = .instant(relevant) }
                return found
            }
            return []
        }
    }
#endif
