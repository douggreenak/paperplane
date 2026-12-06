# Android feasibility

Written 2026-12-06 from the code as it is. Nothing here has been built or run on Android, and the tooling notes come
from general knowledge rather than a trial, so check them before relying on them.

## What carries over

- **The server and its API.** `Server/openapi.yaml` is plain HTTP and JSON with a bearer token, so an Android client
  can sync flights, read observations and events, play back history and make live links without server changes. The
  sync rules are written in the API description.
- **The data model.** `Flight`, `Airport`, `AircraftState` and the sync messages are small JSON shapes with documented
  fields. They are straightforward to mirror as Kotlin data classes.
- **Bundled tables.** `airports.tsv`, `runways.tsv`, `airlines.tsv` and `ontime.tsv` are plain text with documented
  columns and build scripts in `scripts/`.
- **The feeds.** adsb.lol, OpenSky, the FAA's airport status and aviation weather are ordinary HTTP APIs. The rate
  limits and merging rules are in `docs/DATA_SOURCES.md`.

## What has to be written again

| Part | Android equivalent | Notes |
|---|---|---|
| SwiftUI screens | Jetpack Compose | All of it. Layout, navigation and the glass look do not transfer |
| MapKit map | Google Maps Compose or MapLibre | MapLibre avoids a Google account and billing; Google's has better 3D. Aircraft clustering and level of detail are written again either way |
| SwiftData | Room | The schema in `docs/PERSISTENCE.md` maps over directly |
| Widgets | Glance app widgets | Same facts as `GlanceFlight` |
| Live Activities | Live Updates notifications (Android 16 and later) | Needs a server that can push; see below |
| Wallet, boarding pass scan | Google Wallet pass import, CameraX with ML Kit barcode scanning | Same BCBP format |
| Siri and Shortcuts | App Actions, optional | |
| Watch app | Wear OS | Last, if ever |

## Two ways to build it

1. **Kotlin for everything**, using Compose. The clean choice; the parsing, flight tracking, delay rules and sync
   logic in `PaperplaneCore` (about 150 tests) are written again in Kotlin, with those tests as the specification.
2. **Share `PaperplaneCore` through Swift on Android.** The Swift project has an Android workgroup and an SDK in
   preview. Core already builds on Linux (CI builds the server there), which is the closer match, but its pieces that
   use Apple frameworks are guarded rather than portable. Worth a day's trial before choosing; it would save the
   largest rewrite but ties the Android app to a young toolchain.

## Push

Android has no equivalent of the Apple developer account problem: Firebase Cloud Messaging is free. The server would
need a small push sender and a way for the app to register its token; neither exists. This would also be the first push
path of any kind, so it is the same server work that iOS push (#47, #51) would need.

## Effort

Roughly: the live map and My Flights with sync, a few weeks of focused work; widgets, notifications and Live Updates,
a few more. The server needs no change for the first part.

## Recommendation

Do the first part (#83) only after the iOS app settles, in Kotlin with MapLibre, using the server for sync so that
flights entered on one platform appear on the other. Before starting, run the one-day trial of Swift on Android to
see whether sharing Core is practical.
