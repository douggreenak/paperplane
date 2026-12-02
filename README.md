# Paperplane

A single app that replaces **Flighty** and **Flightradar24**: a beautiful personal flight tracker and a full live global flight map, built natively with SwiftUI and Liquid Glass.

- **iOS first**, with native **iPad** and **Mac** versions from one multiplatform codebase
- **Android** is a possible later phase (Kotlin / Jetpack Compose), so the backend and API stay platform-neutral
- **Self-hosted backend** for alerts, Live Activities and delay predictions (planned)
- **Free data feeds first**, with pluggable providers so paid sources can be swapped in later

## Status

Planning. See [docs/ROADMAP.md](docs/ROADMAP.md), the [issues](../../issues) and the GitHub Roadmap project.

## Docs

| Doc | What it covers |
|---|---|
| [ROADMAP](docs/ROADMAP.md) | Phases and milestones |
| [FEATURE_PARITY](docs/FEATURE_PARITY.md) | Every Flighty and Flightradar24 feature, mapped to an issue |
| [DATA_SOURCES](docs/DATA_SOURCES.md) | Where flight data comes from, limits and provider strategy |
| [ARCHITECTURE](docs/ARCHITECTURE.md) | App, backend and data design |

## Requirements

- Xcode 27, Swift 6.4
- iOS / iPadOS / macOS 26 or later (Liquid Glass)

## Legal

Paperplane is a personal, non-commercial project and will never be a paid app. It is not published or distributed. It is not affiliated with Flighty or Flightradar24. Those names are trademarks of their owners and are used here only to describe feature goals. Paperplane must not copy their branding, assets or proprietary data.
