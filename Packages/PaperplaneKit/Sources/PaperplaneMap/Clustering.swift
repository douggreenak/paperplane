import PaperplaneCore

/// What the map draws: one aircraft, or a bubble standing for several.
public enum MapItem: Identifiable, Equatable, Sendable {
    case aircraft(AircraftState)
    case cluster(id: String, coordinate: Coordinate, count: Int)

    public var id: String {
        switch self {
        case .aircraft(let state): state.id.value
        case .cluster(let id, _, _): id
        }
    }
}

public enum Clustering {
    private struct Cell: Hashable {
        var x: Int
        var y: Int
    }

    /// Returns every aircraft while there are at most `limit`. Beyond that, aircraft sharing a grid cell
    /// become one cluster. `selected` is always drawn on its own.
    public static func items(
        for states: [AircraftState],
        in region: BoundingBox,
        limit: Int = 150,
        divisions: Int = 10,
        selected: ICAO24? = nil
    ) -> [MapItem] {
        let visible = states.filter { region.contains($0.coordinate) || $0.id == selected }
        guard visible.count > limit else { return visible.map(MapItem.aircraft) }

        let cellHeight = max(region.latitudeSpan, 0.0001) / Double(divisions)
        let cellWidth = max(region.longitudeSpan, 0.0001) / Double(divisions)
        var cells: [Cell: [AircraftState]] = [:]
        var items: [MapItem] = []
        for state in visible {
            if state.id == selected {
                items.append(.aircraft(state))
                continue
            }
            let cell = Cell(
                x: Int((eastward(state.coordinate.longitude, from: region.west) / cellWidth).rounded(.down)),
                y: Int(((state.coordinate.latitude - region.south) / cellHeight).rounded(.down))
            )
            cells[cell, default: []].append(state)
        }
        for (cell, members) in cells {
            if members.count == 1 {
                items.append(.aircraft(members[0]))
                continue
            }
            let count = Double(members.count)
            let latitude = members.reduce(0) { $0 + $1.coordinate.latitude } / count
            let offset = members.reduce(0) { $0 + eastward($1.coordinate.longitude, from: region.west) } / count
            items.append(
                .cluster(
                    id: "cluster-\(cell.x)-\(cell.y)",
                    coordinate: Coordinate(latitude: latitude, longitude: normalizedLongitude(region.west + offset)),
                    count: members.count
                )
            )
        }
        return items.sorted { $0.id < $1.id }
    }

    private static func eastward(_ longitude: Double, from west: Double) -> Double {
        let offset = longitude - west
        return offset < 0 ? offset + 360 : offset
    }
}
