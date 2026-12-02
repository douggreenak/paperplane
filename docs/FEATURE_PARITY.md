# Feature Parity

Source: **F** = Flighty, **R** = Flightradar24, **B** = both, **P** = Paperplane infrastructure.

| Issue | Feature | Source | Phase |
|---|---|---|---|
| #1 | Create multiplatform Xcode project (iOS, iPadOS, macOS) | P | 0 Foundation |
| #2 | Liquid Glass design system | P | 0 Foundation |
| #3 | Domain models and FlightDataProvider protocol | P | 0 Foundation |
| #4 | Local persistence with SwiftData | P | 0 Foundation |
| #5 | CI: build and test on GitHub Actions | P | 0 Foundation |
| #6 | Networking layer, caching and rate limiting | P | 0 Foundation |
| #7 | OpenSky provider implementation | P | 1 Live Map |
| #8 | adsb.lol and Airplanes.live providers | P | 1 Live Map |
| #9 | Global live aircraft map | B | 1 Live Map |
| #10 | Aircraft detail card | R | 1 Live Map |
| #11 | Flight path trail and planned route | R | 1 Live Map |
| #12 | Map filters | R | 1 Live Map |
| #13 | Search by flight, route, airport, airline, registration | B | 1 Live Map |
| #14 | Map styles, day/night terminator and units | R | 1 Live Map |
| #15 | Nearby aircraft list | R | 1 Live Map |
| #16 | Add a flight by flight number and date | F | 2 My Flights |
| #17 | Add a flight by route and airline | F | 2 My Flights |
| #18 | My Flights list: upcoming and past | F | 2 My Flights |
| #19 | Flight detail view and status timeline | F | 2 My Flights |
| #20 | Inbound aircraft tracking (where is my plane) | F | 2 My Flights |
| #21 | Live in-flight view | F | 2 My Flights |
| #22 | Trips and manual flight entry | F | 2 My Flights |
| #23 | Flight and trip editing, deletion, notes | F | 2 My Flights |
| #24 | Airport database and pages | B | 3 Reference Data |
| #25 | Live airport arrivals and departures board | R | 3 Reference Data |
| #26 | Airport weather (METAR/TAF) | B | 3 Reference Data |
| #27 | Airport delays and disruption status | B | 3 Reference Data |
| #28 | Terminal and gate maps | F | 3 Reference Data |
| #29 | Airline database and pages | B | 3 Reference Data |
| #30 | Aircraft registry and type database | R | 3 Reference Data |
| #31 | Aircraft photos | R | 3 Reference Data |
| #32 | Baggage claim and check-in info | F | 3 Reference Data |
| #33 | 3D map view and cockpit view | R | 4 Map Pro |
| #34 | History playback | R | 4 Map Pro |
| #35 | Weather layers | R | 4 Map Pro |
| #36 | Airspace and ATC layers | R | 4 Map Pro |
| #37 | AR plane spotter | R | 4 Map Pro |
| #38 | Emergency and squawk alerts (7500, 7600, 7700) | R | 4 Map Pro |
| #39 | Additional traffic types | R | 4 Map Pro |
| #40 | Follow aircraft, fleet lists and favorites | R | 4 Map Pro |
| #41 | Receiver contribution (ADS-B feeder) | R | 4 Map Pro |
| #42 | Backend architecture decision | P | 5 Backend |
| #43 | Flight polling and state diff service | P | 5 Backend |
| #44 | Delay prediction service | F | 5 Backend |
| #45 | Connection Assistant logic | F | 5 Backend |
| #46 | API design and versioning | P | 5 Backend |
| #47 | APNs integration | P | 5 Backend |
| #48 | Position and track history storage | P | 5 Backend |
| #49 | Sync across devices | P | 5 Backend |
| #50 | Monitoring, backups and ops | P | 5 Backend |
| #51 | Push notifications for flight changes | F | 6 Alerts and Glanceables |
| #52 | Live Activities and Dynamic Island | F | 6 Alerts and Glanceables |
| #53 | Home and Lock Screen widgets | B | 6 Alerts and Glanceables |
| #54 | Apple Watch app and complications | B | 6 Alerts and Glanceables |
| #55 | Siri, App Intents and Shortcuts | B | 6 Alerts and Glanceables |
| #56 | Aircraft, airport and nearby alerts | R | 6 Alerts and Glanceables |
| #57 | Notification preferences and quiet hours | F | 6 Alerts and Glanceables |
| #58 | Messages app extension and Share Sheet | F | 6 Alerts and Glanceables |
| #59 | Forward-an-email import | F | 7 Import and Social |
| #60 | Gmail, Outlook and iCloud mail scan | F | 7 Import and Social |
| #61 | Calendar import | F | 7 Import and Social |
| #62 | Wallet pass and file import | F | 7 Import and Social |
| #63 | Boarding pass scan | F | 7 Import and Social |
| #64 | Friends and flight sharing | F | 7 Import and Social |
| #65 | Export | B | 7 Import and Social |
| #66 | Passport: lifetime flight stats | F | 8 Insights |
| #67 | Year in review | F | 8 Insights |
| #68 | On-time performance and route analytics | F | 8 Insights |
| #69 | Flight map of all your trips | F | 8 Insights |
| #70 | Mac: sidebar, menu bar, multiple windows, keyboard shortcuts | P | 9 Platform Polish |
| #71 | iPad: multi-column, Stage Manager, pointer and Pencil | P | 9 Platform Polish |
| #72 | Mac menu bar extra and Dock badge | P | 9 Platform Polish |
| #73 | Accessibility | P | 9 Platform Polish |
| #74 | Localization | P | 9 Platform Polish |
| #75 | Performance and battery audit | P | 9 Platform Polish |
| #76 | Trademark and App Store name clearance for Paperplane | P | 10 Release Readiness |
| #77 | Data licensing review | P | 10 Release Readiness |
| #78 | Accounts and authentication | P | 10 Release Readiness |
| #79 | Subscriptions with StoreKit | P | 10 Release Readiness |
| #80 | Privacy policy, App Privacy labels and consent | P | 10 Release Readiness |
| #81 | TestFlight beta and App Store submission | P | 10 Release Readiness |
