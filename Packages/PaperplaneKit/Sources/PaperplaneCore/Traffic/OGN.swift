// The glider connection needs Apple's Network framework.
#if canImport(Network)
    import Foundation
    import Network

    /// One position report from the Open Glider Network, which arrives as a line of APRS.
    enum OGNBeacon {
        /// Nil for anything but an aircraft position that may be shown. Pilots who ask not to be tracked, or fly in
        /// stealth mode, are left out, as are the ADS-B positions the network repeats.
        static func parse(_ line: Substring, at time: Date) -> OtherContact? {
            guard !line.hasPrefix("#"), let colon = line.firstIndex(of: ":") else { return nil }
            let header = line[..<colon]
            let body = line[line.index(after: colon)...]
            guard let arrow = header.firstIndex(of: ">"),
                header[header.index(after: arrow)...].prefix(while: { $0 != "," }) != "OGADSB",
                let position = body.prefixMatch(
                    of: /\/[0-9]{6}h([0-9]{2})([0-9]{2}\.[0-9]{2})([NS]).([0-9]{3})([0-9]{2}\.[0-9]{2})([EW])./),
                let flags = body.firstMatch(of: /\ id([0-9A-F]{2})([0-9A-F]{6})\b/),
                let byte = UInt8(flags.1, radix: 16)
            else { return nil }
            // Bit 7 is stealth, bit 6 no tracking, then four bits of aircraft type.
            guard byte & 0xC0 == 0, let name = name(type: (byte >> 2) & 0x0F) else { return nil }

            // Two optional extra digits give thousandths of a minute.
            let extra = body.firstMatch(of: /!W([0-9])([0-9])!/)
            func degrees(_ whole: Substring, _ minutes: Substring, _ digit: Substring?) -> Double? {
                guard let whole = Double(whole), let minutes = Double(minutes) else { return nil }
                return whole + (minutes + (digit.flatMap { Double($0) } ?? 0) / 1000) / 60
            }
            guard var latitude = degrees(position.1, position.2, extra?.1),
                var longitude = degrees(position.4, position.5, extra?.2)
            else { return nil }
            if position.3 == "S" { latitude = -latitude }
            if position.6 == "W" { longitude = -longitude }

            let rest = body[position.range.upperBound...]
            let motion = rest.prefixMatch(of: /([0-9]{3})\/([0-9]{3})/)
            let feet = rest.firstMatch(of: /A=(-?[0-9]{5,6})/).flatMap { Double($0.1) }
            return OtherContact(
                id: "ogn-\(flags.2)", kind: .gliders, name: name,
                coordinate: Coordinate(latitude: latitude, longitude: longitude),
                course: motion.flatMap { Double($0.1) },
                speed: motion.flatMap { Double($0.2) }.map { $0 * UnitConversion.metersPerSecondPerKnot },
                altitude: feet.map { $0 * UnitConversion.metersPerFoot }, time: time)
        }

        /// Nil for fixed obstacles.
        private static func name(type: UInt8) -> String? {
            switch type {
            case 1: "Glider"
            case 2: "Tow plane"
            case 3: "Helicopter"
            case 4: "Parachute"
            case 5: "Parachute drop plane"
            case 6: "Hang glider"
            case 7: "Paraglider"
            case 8: "Light aircraft"
            case 9: "Jet"
            case 11: "Balloon"
            case 12: "Airship"
            case 13: "Drone"
            case 15: nil
            default: "Aircraft"
            }
        }
    }

    /// A read-only connection to the network's APRS servers for the area last asked about. It closes itself once nobody
    /// has asked for a while.
    actor OGNFeed {
        private var connection: NWConnection?
        private var reader: Task<Void, Never>?
        private var watchdog: Task<Void, Never>?
        private var center: Coordinate?
        /// Kilometers.
        private var radius = 0
        private var latest: [String: OtherContact] = [:]
        private var pending = Data()
        private var lastAsked = Date.distantPast

        private static let largestRadius = 500
        /// Reports older than this are dropped.
        private static let expiry: TimeInterval = 120
        private static let idle: TimeInterval = 60

        /// `radius` is in meters and capped, to go easy on the volunteers' servers.
        func contacts(near wanted: Coordinate, radius meters: Double) async throws -> [OtherContact] {
            lastAsked = .now
            let kilometers = min(Self.largestRadius, max(20, Int(meters / 1000)))
            let moved = center.map { $0.distance(to: wanted) > Double(radius) * 250 } ?? true
            if connection == nil || moved || kilometers > radius * 3 / 2 || kilometers < radius / 3 {
                open(center: wanted, radius: kilometers)
                // Give the first reports a moment to arrive.
                try await Task.sleep(for: .seconds(4))
            }
            guard connection != nil else { throw URLError(.cannotConnectToHost) }
            let cutoff = Date.now.addingTimeInterval(-Self.expiry)
            latest = latest.filter { $0.value.time >= cutoff }
            return latest.values.sorted { $0.id < $1.id }
        }

        private func open(center: Coordinate, radius: Int) {
            close()
            self.center = center
            self.radius = radius
            let connection = NWConnection(host: "aprs.glidernet.org", port: 14580, using: .tcp)
            self.connection = connection
            connection.start(queue: .global(qos: .utility))
            // A passcode of -1 means listening only.
            let login = String(
                format: "user PPLANE pass -1 vers Paperplane 0.1 filter r/%.3f/%.3f/%d\r\n", center.latitude,
                center.longitude, radius)
            connection.send(content: Data(login.utf8), completion: .contentProcessed { _ in })
            reader = Task { await read(connection) }
            watchdog = Task {
                while (try? await Task.sleep(for: .seconds(15))) != nil {
                    if Date.now.timeIntervalSince(lastAsked) > Self.idle {
                        close()
                        return
                    }
                }
            }
        }

        private func close() {
            reader?.cancel()
            watchdog?.cancel()
            connection?.cancel()
            connection = nil
            latest = [:]
            pending = Data()
        }

        private func read(_ source: NWConnection) async {
            while !Task.isCancelled, let chunk = await Self.receive(source) {
                guard connection === source else { return }
                consume(chunk)
            }
            if connection === source { connection = nil }
        }

        private func consume(_ chunk: Data) {
            pending.append(chunk)
            while let end = pending.firstIndex(of: UInt8(ascii: "\n")) {
                let line = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
                pending = Data(pending[pending.index(after: end)...])
                if let contact = OGNBeacon.parse(line[...], at: .now) { latest[contact.id] = contact }
            }
            // A line this long isn't from this service.
            if pending.count > 4096 { pending = Data() }
        }

        /// Nil once the connection has ended.
        private static func receive(_ connection: NWConnection) async -> Data? {
            await withCheckedContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { data, _, isComplete, error in
                    if let data, !data.isEmpty {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(returning: error != nil || isComplete ? nil : Data())
                    }
                }
            }
        }
    }
#endif
