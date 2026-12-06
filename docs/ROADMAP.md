# Roadmap

Each phase is a GitHub milestone. Phases are ordered by dependency, not by calendar.

| # | Milestone | Goal |
|---|---|---|
| 0 | Foundation | Multiplatform Xcode project, Liquid Glass design system, data layer, CI |
| 1 | Live Map | Global live aircraft map with filters, detail cards and search |
| 2 | My Flights | Personal trip tracking: add flights, status timeline, history |
| 3 | Reference Data | Airports, airlines, aircraft databases, boards and photos |
| 4 | Map Pro | 3D view, playback, weather and airspace layers, AR, emergencies |
| 5 | Backend | Self-hosted server: polling, delay prediction, push, sync, auth |
| 6 | Alerts and Glanceables | Push alerts, Live Activities, widgets, Watch, Siri |
| 7 | Import and Social | Email/calendar import, sharing, friends, exports |
| 8 | Insights | Passport stats, year in review, on-time analytics |
| 9 | Platform Polish | iPad and Mac depth, accessibility, localization, performance |
| 10 | Android | Feasibility and port (optional) |

## Decisions so far

- Name: **Paperplane**
- Data: free feeds first (OpenSky, adsb.lol), provider abstraction for paid sources later
- Ship target: personal use only. Never a paid app, and no App Store publishing or distribution
- Backend: self-hosted and optional ([ADR 1](adr/0001-backend.md)). The app works on-device with no server
- Android: later, only if time allows

## Open questions

- Schedules, gates and baggage claims outside the US: no free source found. US airlines have usual schedules from public DOT data (see DATA_SOURCES)
- Where the server will run (home server, VPS). A container is provided; see [Server](../Server/README.md)
