# Architecture (draft)

## App

- SwiftUI multiplatform target: iOS, iPadOS, macOS
- Liquid Glass via system materials and `glassEffect`, with standard controls wherever possible
- MapKit for the 2D and 3D map, with a Metal overlay if aircraft counts need it
- SwiftData for local persistence, CloudKit sync as an option
- Swift Concurrency throughout, `@Observable` models
- Modules (Swift packages): `PaperplaneCore` (models, providers), `PaperplaneUI` (design system), `PaperplaneMap`, `PaperplaneTrips`, feature packages as needed

## Data layer

```
UI -> Repository -> FlightDataProvider (protocol) -> OpenSky | adsb.lol | Airplanes.live | server
                         |
                    Cache (SwiftData, in-memory tiles)
```

## Backend (Phase 5, self-hosted)

An optional server in `Server/`, decided in [adr/0001](adr/0001-backend.md).

- Polls the free feeds for followed flights, diffs what it sees into events, and estimates delays
- Syncs flights between devices and serves live links
- Records flight paths, and the traffic of a chosen area, for playback
- API versioned and described in `Server/openapi.yaml`, so an Android client can use it
- Containerized, deployable to a home server or VPS
- Not built: APNs push and Live Activity updates, which need a paid developer account

## Cross-platform considerations

Keep the wire format (JSON) and API documented separately from Swift types, so an Android client does not require
backend changes.
