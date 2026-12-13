# Paperplane

A single app that replaces **Flighty** and **Flightradar24**: a beautiful personal flight tracker and a full live global flight map, built natively with SwiftUI and Liquid Glass.

- **iOS first**, with native **iPad** and **Mac** versions from one multiplatform codebase
- **Android** is a possible later phase (Kotlin / Jetpack Compose), so the backend and API stay platform-neutral
- **Optional self-hosted server** for watching flights, syncing devices, delay estimates, playback and live links
- **Free data feeds first**, with pluggable providers so paid sources can be swapped in later

## Status

Foundation (phase 0), most of the live map (phase 1) and My Flights (phase 2), airport pages (phase 3), parts of Map
Pro (phase 4, including weather and airspace layers), a first self-hosted server (phase 5), reading your own ADS-B receiver, widgets, Live Activities,
reminders, Shortcuts and a basic Apple Watch app (phase 6), import and export (phase 7), insights (phase 8, with a
year in review), and two-column layouts, a menu bar item and a Dock badge for iPad and Mac (phase 9). Flights keep
seat, confirmation code, cabin and tags. Flight times for US airlines come from their usual schedule over the last month; for other airlines, and for
changes to times, they are entered by hand. See [docs/ROADMAP.md](docs/ROADMAP.md), the [issues](../../issues) and the GitHub Roadmap project.

## Build

```sh
brew install xcodegen
xcodegen generate            # creates Paperplane.xcodeproj
open Paperplane.xcodeproj
swift test --package-path Packages/PaperplaneKit
swift test --package-path Server
xcodebuild test -project Paperplane.xcodeproj -scheme PaperplaneUITests -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

The app icon is original artwork drawn by `swift scripts/make_icon.swift`.

The UI tests have not passed yet: on the first development machine the test runner hung before connecting on both the
iOS 26.5 and 27.0 simulators, so CI does not run them.

Widgets, Live Activities and the Apple Watch app go with the iPhone version only. The watch app and its complications
show upcoming flights sent by the iPhone; that delivery hasn't been confirmed yet, because the simulator never
registers the watch app as installed. The nearby aircraft widget looks around the device's location when widgets may use
it, or else where the Nearby list last found you. Aircraft photos
come from Wikimedia Commons and terminal maps from OpenStreetMap. Alerts for
watched aircraft and saved airports are checked only while the app is open. With no server, reminders and Live Activities use the entered times and only
change while the app is open. Device builds are signed with the Bethel Church (Fairbanks) team, set as `DEVELOPMENT_TEAM` in `project.yml`, which
holds the app group `group.com.bethelfairbanks.paperplane`. To build with another team, change both the team and the
`com.bethelfairbanks` identifiers, because an identifier can only belong to one team.

Shortcuts and Siri can say what your next flight is doing, list upcoming flights, check one of them, and log a new
flight without opening the app (an arrival time left out is estimated from the distance).

Search finds airlines by name or code, and flights written either way (`AS65` or `Alaska 65`). Airline pages show codes
and hubs from Wikidata, the airline's aircraft in the air when asked, and your own record with it. There are no logos.

A flight, an airline or an airport shows its on-time record from US Department of Transportation figures for the past year.
That covers US airlines flying inside, into or out of the United States, and nothing elsewhere.

The map has weather layers (NOAA radar for the United States, satellite clouds worldwide, lightning for the Americas
and the Pacific, SIGMETs and airport weather) and FAA airspace, control boundaries and airways. Radar, clouds and
lightning are drawn as coarse squares, because the system map can't lay a picture over the ground.

The map can also show gliders and paragliders from the Open Glider Network, ships in the Baltic and Finnish waters,
and roughly where the crewed space stations are. Helicopters, balloons, drones and ground vehicles come with the
ordinary traffic and have their own icons and filters.

For US registered aircraft, their details and a search for the tail number show the FAA's record: serial number, year
built, model and registered owner.

You can run your own [server](Server/README.md). With it set up in Settings, flights sync between devices, each flight
shows what the server has seen of it and a delay estimate, past traffic and flight paths can be played back, and a
flight can be shared by link. Its alerts reach a device only while the app is running; there are no push
notifications.

On iPad and Mac the map's options menu can open the map in a window of its own, for example to fill a second screen.

The modules `PaperplaneCore`, `PaperplaneUI`, `PaperplaneMap`, `PaperplaneTrips` and `PaperplaneAirports` are targets of one local package,
`Packages/PaperplaneKit`. Settings has a demo traffic switch for working without the live feeds.

## Docs

| Doc | What it covers |
|---|---|
| [ROADMAP](docs/ROADMAP.md) | Phases and milestones |
| [FEATURE_PARITY](docs/FEATURE_PARITY.md) | Every Flighty and Flightradar24 feature, mapped to an issue |
| [DATA_SOURCES](docs/DATA_SOURCES.md) | Where flight data comes from, limits and provider strategy |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | App, backend and data design |
| [Server](Server/README.md) | Running your own server, and its [API](Server/openapi.yaml) |
| [PERSISTENCE](docs/PERSISTENCE.md) | SwiftData schema, migrations and the CloudKit decision |
| [PERFORMANCE](docs/PERFORMANCE.md) | Measured CPU and memory use |
| [ANDROID](docs/ANDROID.md) | What an Android version would take |

## Requirements

- Xcode 27, Swift 6.4
- iOS / iPadOS / macOS 26 or later (Liquid Glass)

## Legal

Paperplane is a personal, non-commercial project and will never be a paid app. It is not published or distributed. It is not affiliated with Flighty or Flightradar24. Those names are trademarks of their owners and are used here only to describe feature goals. Paperplane must not copy their branding, assets or proprietary data.
