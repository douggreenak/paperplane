# Paperplane server

A small server for one household. While it runs it watches your followed flights, keeps your devices' flights the
same, records positions for playback, estimates delays and serves live links. The app works without it.

## Run it

With Docker, from the repository root:

```sh
docker compose -f Server/compose.yaml up -d --build
docker compose -f Server/compose.yaml exec paperplane cat /data/token
```

Or on a Mac, without Docker:

```sh
swift run --package-path Server -c release paperplane-server
cat data/token
```

Then in the app open Settings, **My server**, and enter the address and the token.

The server speaks plain HTTP and listens only to its own machine. To reach it from a phone, put it behind a reverse
proxy that adds TLS, or on a private network such as a VPN. Over plain HTTP on any other network the token and your
bookings can be read in transit. Apple's networking rules may also block plain HTTP to anything but local addresses.

## Settings

| Variable | Default | Meaning |
|---|---|---|
| `PAPERPLANE_DATA` | `data` | Where everything is kept |
| `PAPERPLANE_HOST` | `127.0.0.1` | Address to listen on |
| `PAPERPLANE_PORT` | `8787` | Port |
| `PAPERPLANE_TOKEN` | made and saved in `data/token` | Access token, at least 16 characters |
| `PAPERPLANE_RECORD` | none | `south,west,north,east` of an area whose traffic is recorded |
| `PAPERPLANE_RECORD_SECONDS` | `300` | How often the area is recorded, 60 to 3600 |
| `PAPERPLANE_HISTORY_DAYS` | `7` | How long area traffic is kept |
| `PAPERPLANE_HISTORY_MB` | `500` | Size limit; the oldest traffic goes first |
| `PAPERPLANE_ALERT_URL` | none | Where to post an alert when checks keep failing |
| `PAPERPLANE_RECEIVER` | none | Your own ADS-B receiver (see below) |
| `PAPERPLANE_DEMO` | off | `1` uses made-up traffic |

## Your own receiver

With a home RTL-SDR receiver running readsb, dump1090 or tar1090, set `PAPERPLANE_RECEIVER` to its host (such as
`pi.local:8080`) or to the full address of its `aircraft.json`. The server then takes what it hears alongside the
public feeds, both for followed flights and for the recorded area. It reads from the receiver; nothing is sent on to
any public network. To share your receiver with those, use their own feeder software.

## Looking after it

- `GET /health` answers without a token. `GET /v1/status` and `/v1/metrics` need it; `metrics` is one number per line
  for whatever monitor you use.
- With `PAPERPLANE_ALERT_URL` set, `{"text": "…"}` is posted there once checks have failed for fifteen minutes, and
  again when they work. A server that has stopped can't say so: watch `/health` from elsewhere for that.
- Logs go to standard error: starting, trouble and recovery.
- Area traffic is kept in full for a day, then thinned to one picture every fifteen minutes.
- `data/state.json` holds flights, events and links. A copy is made each day in `data/backups`, and fourteen are kept.
  They are on the same disk, so copy the data folder elsewhere too.
- To restore, stop the server, run `paperplane-server restore data/backups/state-<day>.json` and start it again.
  Devices notice and send anything the backup lacks.
- With Docker: `docker compose -f Server/compose.yaml run --rm paperplane restore /data/backups/state-<day>.json`.

## What to expect

- **Alerts** reach a device only while the app is running and has synced; there are no push notifications. Apple's
  push service needs a paid developer account.
- **Delay estimates** are a few rules (the arriving aircraft, FAA notices, bad weather, past flights of the same
  number), not a trained model. The server records how far off they were.
- **Flight data** comes from free community feeds. A flight nobody receives is simply not seen, and a landing may be
  assumed from the signal ending beside the destination. There is no schedule source, so gates and cancellations are
  not detected.
- **Sync** keeps whole flights; when two devices change the same one, the last to sync wins.
- **Live links** work only for people who can reach your server. Anyone holding the link sees the flight until it
  expires a day after arrival or you turn it off.
- One token gives full access. There are no separate accounts.

The API is described in [openapi.yaml](openapi.yaml).

## Test

```sh
swift test --package-path Server
```
