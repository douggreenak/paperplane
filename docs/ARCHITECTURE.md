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

- Tracks the set of flights users follow, polls providers, diffs state
- Delay prediction service
- APNs push and Live Activity updates
- Sync API, versioned and platform-neutral so an Android client can use it
- Containerized, deployable to a home server or VPS

## Cross-platform considerations

Keep the wire format (JSON or protobuf) and API documented separately from Swift types, so an Android client does not require backend changes.
