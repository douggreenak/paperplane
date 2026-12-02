# Data Sources

Verify each provider's current terms, rate limits and pricing before depending on it. These notes are a starting point, not a guarantee.

## Live position (ADS-B)

| Source | Cost | Notes |
|---|---|---|
| OpenSky Network | Free, rate-limited | Research-oriented, non-commercial terms, anonymous access is heavily limited |
| adsb.lol | Free | Community feed, open data |
| Airplanes.live | Free | Community feed, check terms for app use |
| ADS-B Exchange | Paid API | Unfiltered feed |
| Own receiver (RTL-SDR) | Hardware cost | Possible later for local coverage and feeding |

## Schedules, gates, delays, history

Free sources are weak here. Options to evaluate: AeroDataBox, AviationStack, FlightAware AeroAPI, Cirium, OAG. Delay prediction will be our own model fed by history, weather and inbound aircraft position.

## Reference data

- Airports and runways: OurAirports (public domain)
- Airlines and routes: OpenFlights, OurAirports
- Aircraft registry: FAA releasable database, other national registries
- Aircraft type data: ICAO doc 8643
- Weather: aviationweather.gov (METAR, TAF), NOAA radar tiles
- Photos: needs a licensed or open source, never scraped

## Strategy

All data access goes through a `FlightDataProvider` protocol so sources can be swapped, merged or cached. Responses are normalized into one internal model. Nothing in the UI knows which provider answered.

## Known gaps versus the originals

- Flightradar24's receiver network, MLAT and satellite coverage cannot be replicated
- Flighty's licensed schedule feeds and tuned prediction models cannot be replicated on day one
- Features that depend on these will ship in a degraded form and be flagged in the UI
