import PaperplaneCore
import PaperplaneUI
import SwiftData
import SwiftUI

/// Shows the changes of planes either side of a flight.
struct ConnectionSection: View {
    let flightID: UUID
    @Query private var records: [FollowedFlight]

    var body: some View {
        let connections = Connection.find(in: records.compactMap { try? $0.flight() })
            .filter { $0.inbound.id == flightID || $0.outbound.id == flightID }
        if !connections.isEmpty {
            Section {
                ForEach(connections, id: \.self) { connection in
                    ConnectionRow(connection: connection, isArriving: connection.outbound.id == flightID)
                }
            } header: {
                Text("Connections")
            } footer: {
                Text(
                    "Based on the times entered and a general rule of thumb. Other flights listed come from usual "
                        + "schedules, not from what is open to book. Check with your airline.")
            }
        }
    }
}

private struct ConnectionRow: View {
    let connection: Connection
    /// True when the flight being viewed is the one that follows the layover.
    let isArriving: Bool

    var body: some View {
        let other = isArriving ? connection.inbound : connection.outbound
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Label(title, systemImage: symbol)
                .foregroundStyle(color)
                .font(.headline)
            Text(
                "\(isArriving ? "From" : "To") \(other.number) at \(connection.airport.code) · "
                    + "allow \(FlightFormat.duration(connection.suggestedMinimum))"
            )
            .font(.subheadline)
            ForEach(alternatives, id: \.self) { item in
                Text(
                    "\(item.flight.designator) leaves \(FlightFormat.time(item.departure, at: connection.airport)) "
                        + "for \(item.flight.destination)"
                )
                .font(.caption)
            }
            if connection.changesTerminal {
                Text(
                    "Terminal \(connection.inbound.destination.terminal ?? "") to "
                        + "\(connection.outbound.origin.terminal ?? "")"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Other flights to the same place that leave in time, from the usual schedules.
    private var alternatives: [Connection.Alternative] {
        connection.alternatives(in: .bundled)
    }

    private var title: String {
        let time = FlightFormat.duration(abs(connection.layover))
        return switch connection.risk {
        case .missed: "Missed by \(time)"
        case .tight: "Tight: \(time)"
        case .comfortable: "\(time) layover"
        }
    }

    private var symbol: String {
        switch connection.risk {
        case .missed: "xmark.octagon.fill"
        case .tight: "exclamationmark.triangle.fill"
        case .comfortable: "checkmark.circle.fill"
        }
    }

    private var color: Color {
        switch connection.risk {
        case .missed: Palette.disrupted
        case .tight: .orange
        case .comfortable: Palette.onTime
        }
    }
}
