# Data Sources

Verify each provider's current terms, rate limits and pricing before depending on it. These notes are a starting point, not a guarantee.

## Live position (ADS-B)

| Source | Cost | Notes |
|---|---|---|
| OpenSky Network | Free, rate-limited | Research-oriented, non-commercial terms, anonymous access is heavily limited |
| adsb.lol | Free | Community feed, open data |
| ADS-B Exchange | Paid API | Unfiltered feed |
| Own receiver (RTL-SDR) | Hardware cost | Possible later for local coverage and feeding |

### Observed limits (2026-12-03)

- adsb.lol sends `x-ratelimit-limit: 500` with a 24 hour window
- OpenSky anonymous access has 400 credits a day; a small bounding box costs 1, a worldwide query 4
- Airplanes.live is not used: it asks clients to register first, and its terms are not free for this purpose
- adsb.lol queries are capped at a 250 nautical mile radius, so wide views are only partly covered by it
- The nearby aircraft widget asks adsb.lol about every 30 minutes, roughly 48 of the 500 daily requests;
  iOS decides the actual timing
- Watched aircraft alerts, when switched on, look up at most five aircraft every five minutes while the app is open:
  up to 60 lookups an hour, each of which may ask both feeds

Polling both feeds every 20 seconds uses up a day's allowance in roughly 2 to 3 hours of open map.

## Lookups used by the live map

| Source | Used for | Notes |
|---|---|---|
| adsbdb.com | Route and airline by callsign, registry entry by ICAO 24 | Free, crowd-sourced. Shows the usual route for a callsign, which can be wrong for today's flight |
| OpenSky `/tracks/all` | Path flown so far | Marked experimental by OpenSky, no speed values. Charged as 4 credits here |
| adsb.lol `/v2/callsign`, `/reg`, `/type` | Worldwide search | Counts against the 500 daily requests. Only finds aircraft currently being received |
| adsbdb.com `/aircraft/{registration}` | Watching an aircraft by tail number | Used when the live feeds don't see it |

Selecting an aircraft costs about 4 OpenSky credits.

Searching by route (`ANC-SEA`) fetches the traffic between the two airports and looks up the usual route of up to 30
airline callsigns on the way. On 2026-12-04 a live ANC–SEA search found nothing, and several of the usual routes that
adsbdb returned did not fit where the aircraft were, so treat an empty result as unknown.

## Bundled airport table

`Packages/PaperplaneKit/Sources/PaperplaneCore/Resources/airports.tsv` holds airports with an IATA code, built by
`scripts/build_airports.py` from OurAirports (public domain) with time zones from OpenFlights (ODbL). The columns are IATA,
ICAO, name, city, country, latitude, longitude, time zone, rank and elevation in feet. On 2026-12-03:
8,953 airports, of which 3,576 had no OpenFlights time zone. Those are looked up with Apple's reverse geocoder when
picked.

| Source | Used for | Notes |
|---|---|---|
| aviationweather.gov `/api/data/metar`, `/taf` | Airport weather | Free. Answers 204 for stations that don't report. Cached 5 minutes |
| nasstatus.faa.gov `/api/airport-status-information` | US delays, ground stops, closures | XML, US airports only. Many "closures" restrict only some traffic. Cached 2 minutes |

`runways.tsv` beside the airport table comes from the OurAirports runway file.

## Aircraft registry

US tail numbers are looked up on the FAA's public aircraft inquiry page (registry.faa.gov) when someone views that
aircraft: serial number, manufacturer, model, year built, type, engines, status and owner's name. The owner's address is
on the page and is not read. The site's robots.txt on 2026-12-04 did not exclude this path. It is a web page, not an
API, so a redesign will break it. Limited to 200 lookups a day, cached for a day. The FAA's bulk download answered 503
to an automated request. No registry for other countries, no ICAO 8643 type table and no ownership history are read.

## Bundled airline table

`Resources/airlines.tsv` holds airlines with an ICAO code from Wikidata (CC0), built by `scripts/build_airlines.py`.
Airlines marked as dissolved are left out. On 2026-12-04: 1,610 airlines. Coverage and accuracy, especially of hubs,
vary. The Wikidata query service was limiting requests to one a minute that day.

Airline logos are not shown. They are trademarks and mostly not freely licensed, and no source with clear terms has
been chosen. An airline page's list of aircraft in the air asks the feeds for all traffic (4 OpenSky credits) only when
tapped, and counts callsigns, so it is not a fleet list.

## Usual schedules

| Source | Used for | Notes |
|---|---|---|
| US Department of Transportation, on-time performance (Marketing Carrier) | When a US airline's flight number usually leaves, how long it is scheduled to take and on which weekdays | Public domain. `scripts/build_schedule.py` boils the last 35 days of the files down to a bundled table of about 1.2 MB |

This fills in the add-flight form (by flight number, or by route), lists a few other flights from the layover airport
when a connection is tight or missed, and shows the next usual departures on an airport's page. It is what flights did
in the last month, not a published schedule: a new timetable, a seasonal flight or a one-off is not in it. It covers US
airlines on flights inside, into and out of the United States. There is no live status in it: gates, terminals,
baggage claims and cancellations are not known. Other airlines still need their times entered by hand.

Sources looked at and not used: OpenSky's flight history (needs an account), Alaska Airlines' developer portal (needs
registration, terms not public), and the free tiers of AeroDataBox, Aviationstack and similar services, which are a few
hundred requests a month and need a key.

## On-time record

| Source | Used for | Notes |
|---|---|---|
| US Department of Transportation, on-time performance (Marketing Carrier) | Arrival and departure punctuality and cancellations for a flight number on a route, an airline and an airport | Public domain. A year of monthly files is boiled down by `scripts/build_ontime.py` into a bundled table of about 0.8 MB |

It covers flights of US airlines inside, into and out of the United States for the twelve months it names, and says
nothing of other airlines or routes. A flight number counts only if it ran 100 times in the period, so a route's total
leaves out its rarer numbers. "Late" is the DOT's 15 minutes after schedule. The table is a snapshot: it is rebuilt by
downloading newer files, not by the app. Besides this, the app shows punctuality for the user's own flights.

## Other traffic

| Source | Used for | Notes |
|---|---|---|
| Open Glider Network APRS (`aprs.glidernet.org:14580`) | Gliders, paragliders, balloons and others with FLARM or OGN trackers | Read-only login, volunteer run. Radius capped at 500 km, closed after a minute unused. Beacons flagged stealth or no-tracking are dropped, as are repeated ADS-B ones. No registrations are shown. ODbL |
| meri.digitraffic.fi AIS | Ships | Fintraffic, CC BY 4.0. Baltic and Finnish waters only. No free worldwide ship feed was found |
| celestrak.org station orbits | International Space Station and Tiangong | Fetched at most every 6 hours. Two body motion with J2 drift, not SGP4. On 2026-12-04 it was about 15 km from wheretheiss.at for the ISS with orbits 16 hours old |

## Map layers and your own receiver

- Airport weather categories, wind, temperature and SIGMETs: aviationweather.gov (free, US government). SIGMETs are
  worldwide
- Airspace: FAA open data (Class B, C, D and special use). United States only, outlines simplified to about 200 m
- Radar: NOAA's base reflectivity services (contiguous US, Alaska, Hawaii, Caribbean, Guam). Clouds: nowCOAST's
  global infrared mosaic, where very cold ground can look like cloud. Lightning: nowCOAST's 15 minute strike density,
  25° S to 80° N and 110° E to 0°. All are free US government services, cached 5 minutes and read into a grid of at
  most 96 squares across
- Control boundaries (ARTCC and FIR) and airways: FAA open data. United States and the neighboring regions it lists
- Own receiver: the `aircraft.json` from readsb, dump1090 or tar1090 on the local network, read only
- None of this is suitable for planning or conducting a flight

## Import and export

- Boarding passes: the barcode (IATA Resolution 792) holds the flight and day but no times or year. Paperplane takes
  the nearest matching date and asks you to check the times
- Wallet passes (`.pkpass`), photos and PDFs are read for that barcode. Signatures are not verified
- Calendar events and `.ics` files need both a flight number and two airport codes in the text
- CSV needs a header row with flight number, from and to, plus a departure time or `Date` column
- Flighty column names such as `Take off (Scheduled)`, `Tail Number` and `Cabin Class` follow the
  [timelinize importer](https://gitdab.com/cobertos/timelinize/src/branch/main/datasources/flighty/csvfields.go).
  The `Gate Departure`/`Gate Arrival` and `Canceled` columns are assumed. No import has been tried with a real export
  file from another app
- Paperplane's own CSV carries scheduled and actual times, booking details, terminals and gates. The PDF log is for
  printing and can't be imported
- Everything is processed on the device

## How followed flights are matched to aircraft

The free feeds have no flight assignments. Paperplane converts the flight number to a likely callsign (`AS65` to
`ASA65`), or uses a tail number the user typed, and rejects aircraft far from the route. Airlines don't always use the
matching callsign, so some flights won't be found. An open flight is checked once a minute.

## Schedules, gates, delays, history

Free sources are weak here. Options to evaluate: AeroDataBox, AviationStack, FlightAware AeroAPI, Cirium, OAG. Delay prediction will be our own model fed by history, weather and inbound aircraft position.

## Reference data

- Airports and runways: OurAirports (public domain)
- Airlines and routes: OpenFlights, OurAirports
- Aircraft registry: FAA releasable database, other national registries
- Aircraft type data: ICAO doc 8643
- Weather: aviationweather.gov (METAR, TAF), NOAA radar tiles
- Photos: Wikimedia Commons only, see below

## Strategy

All data access goes through a `FlightDataProvider` protocol so sources can be swapped, merged or cached. Responses are normalized into one internal model. Nothing in the UI knows which provider answered.

## Known gaps versus the originals

- Flightradar24's receiver network, MLAT and satellite coverage cannot be replicated
- Flighty's licensed schedule feeds and tuned prediction models cannot be replicated on day one
- Features that depend on these will ship in a degraded form and be flagged in the UI

## Aircraft photos

Photos come from Wikimedia Commons, which only hosts freely licensed media. The app searches for the registration, keeps
files whose title or categories name it, shows the author and license under the picture and links to the file's page.
Only the registration is sent. Coverage is good for airliners and patchy for small aircraft; nothing is shown when there
is no match. Planespotters and airport-data photos aren't used: their images aren't openly licensed.

## Terminal and gate maps

| Source | Verdict |
|---|---|
| OpenStreetMap (ODbL) via Overpass | Used. Terminal outlines and gate numbers, with attribution on the map |
| Apple Maps indoor maps | Appear on some airports in MapKit, with no gate data an app can read |
| Airport authority and airline maps | Copyrighted, with no reuse license |
| Commercial indoor map vendors | Paid licenses |

Coverage depends on OpenStreetMap volunteers: some airports have every gate, others none. Only what lies within 5 km of
the airport's reference point is fetched, so the far ends of very large airports can be missed. Overpass is a shared
volunteer server, so layouts are saved for 30 days and requests are limited to 100 a day.
