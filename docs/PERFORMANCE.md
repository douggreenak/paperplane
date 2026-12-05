# Performance

Measured 2026-12-04 on a Mac (Apple M5, macOS 27), Debug build, demo traffic (60 aircraft around Anchorage), over 60
seconds after a 30 second warm-up. CPU is process time as a share of one core. Memory is the `footprint` figure.

| Screen | CPU before | CPU after | Memory |
|---|---|---|---|
| Map showing, default zoom | 7.8% | 2.9% | 200 to 290 MB |
| Map showing, night overlay off | 7.9% | 2.9% | 200 to 290 MB |
| My Flights | 0.4% | 0.1% | 70 to 90 MB |
| Settings, after visiting the map | 0.4% | 0.0% | 80 to 85 MB |

"Before" and "after" are around the change that made the redraw rate follow the zoom: the map used to rebuild once a
second at any zoom; now it redraws about as often as a jet crosses one point of screen, between 1 and 5 seconds, and
every second while following an aircraft or replaying.

## Background activity

- Polling and layer refreshes stop when the map is hidden or the app goes to the background, which the near-zero
  figures for other screens reflect
- Nothing runs in the background on iPhone: there are no background modes. Widgets refresh on the system's schedule
- The Mac Dock badge is recounted every five minutes while the app runs

## Large traffic

Filtering, projecting and clustering 10,000 simulated aircraft takes about 8 ms per redraw in a Debug build, and only
cluster bubbles are drawn at that zoom.

## Not measured

- iPhone or iPad hardware, battery drain and thermal behaviour
- Frame rate and GPU time while panning
- 10,000 aircraft from a live feed: the free feeds don't supply that in normal use
