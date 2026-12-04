import Foundation

/// The IATA bar coded boarding pass format (Resolution 792). Only the mandatory fields are read.
public enum BoardingPass {
    public struct Leg: Hashable, Sendable {
        public var bookingReference: String
        public var origin: String
        public var destination: String
        public var carrier: String
        public var flightNumber: String
        /// Day of the year, 1 to 366. The year isn't encoded.
        public var dayOfYear: Int
        public var seat: String
        /// The compartment letter printed on the pass.
        public var compartment: String
    }

    /// Nil when the text isn't a boarding pass.
    public static func parse(_ message: String) -> [Leg]? {
        let characters = Array(message)
        guard characters.count >= 60, characters[0] == "M", let count = characters[1].wholeNumberValue,
            (1...4).contains(count)
        else { return nil }

        var position = 23  // after format code, leg count, passenger name and ticket indicator
        var legs: [Leg] = []
        func take(_ length: Int) -> String? {
            guard position + length <= characters.count else { return nil }
            defer { position += length }
            return String(characters[position..<position + length]).trimmingCharacters(in: .whitespaces)
        }
        for _ in 0..<count {
            guard let reference = take(7), let origin = take(3), let destination = take(3), let carrier = take(3),
                let number = take(5), let date = take(3), let compartment = take(1), let seat = take(4), take(5) != nil,
                take(1) != nil, let size = take(2).flatMap({ Int($0, radix: 16) }),
                origin.count == 3, destination.count == 3, !carrier.isEmpty,
                let day = Int(date), (1...366).contains(day)
            else { break }
            let digits = number.drop { $0 == "0" }
            legs.append(
                Leg(
                    bookingReference: reference, origin: origin, destination: destination, carrier: carrier,
                    flightNumber: String(digits), dayOfYear: day, seat: String(seat.drop { $0 == "0" }),
                    compartment: compartment))
            position += size
        }
        return legs.isEmpty ? nil : legs
    }

    /// The date with that day of the year closest to `now`, as a wall time.
    static func day(_ dayOfYear: Int, near now: Date) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = WallClock.utc
        let year = calendar.component(.year, from: now)
        return [year - 1, year, year + 1]
            .compactMap { year -> Date? in
                guard let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)),
                    let date = calendar.date(byAdding: .day, value: dayOfYear - 1, to: start),
                    calendar.component(.year, from: date) == year
                else { return nil }
                return date
            }
            .min { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) }
    }

    public static func candidates(from message: String, now: Date = .now) -> [ImportCandidate] {
        (parse(message) ?? []).map { leg in
            // Only the unambiguous compartment letters; the rest are fare classes that differ by airline.
            let cabin: CabinClass? =
                switch leg.compartment {
                case "F": .first
                case "J": .business
                case "W": .premiumEconomy
                case "Y": .economy
                default: nil
                }
            var candidate = ImportCandidate(
                number: leg.carrier + leg.flightNumber,
                originCode: leg.origin,
                destinationCode: leg.destination,
                day: day(leg.dayOfYear, near: now))
            let booking = Booking(
                seat: leg.seat.isEmpty ? nil : leg.seat,
                confirmationCode: leg.bookingReference.isEmpty ? nil : leg.bookingReference, cabin: cabin)
            candidate.booking = booking.isEmpty ? nil : booking
            return candidate
        }
    }
}
