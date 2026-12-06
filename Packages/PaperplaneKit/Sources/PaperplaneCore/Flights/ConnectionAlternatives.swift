import Foundation

extension Connection {
    /// A flight from the layover airport to the same destination that leaves in time.
    public struct Alternative: Hashable, Sendable {
        public var flight: ScheduledFlight
        public var departure: Date
        public var arrival: Date
    }

    /// Other flights, by their usual schedule, from here to where the next flight goes, that leave after this
    /// flight's best known arrival and the suggested minimum. Empty for a comfortable connection. Whether they have
    /// seats, or whether the airline would book them, is not known.
    public func alternatives(in schedule: ScheduleDatabase, limit: Int = 4) -> [Alternative] {
        guard risk != .comfortable, let from = airport.iata, let to = outbound.destination.airport.iata,
            let zone = airport.timeZone, let arrives = inbound.arrivalTime
        else { return [] }
        let ready = arrives.addingTimeInterval(suggestedMinimum)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let own = outbound.number.uppercased().filter { !$0.isWhitespace }
        var found: [Alternative] = []
        for offset in 0...1 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: ready)) else {
                continue
            }
            let parts = calendar.dateComponents([.year, .month, .day, .weekday], from: day)
            guard let year = parts.year, let month = parts.month, let date = parts.day, let weekday = parts.weekday
            else { continue }
            let iso = (weekday + 5) % 7 + 1
            for flight in schedule.flights(from: from, to: to) where flight.runs(onWeekday: iso) {
                guard flight.designator != own,
                    let times = flight.instants(year: year, month: month, day: date, originZone: zone),
                    times.departure >= ready, times.departure < ready.addingTimeInterval(24 * 3600)
                else { continue }
                found.append(Alternative(flight: flight, departure: times.departure, arrival: times.arrival))
            }
        }
        return Array(found.sorted { $0.departure < $1.departure }.prefix(limit))
    }
}
