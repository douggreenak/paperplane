# 1. Backend: a small Swift server with files for storage

Date: 2026-12-05. Status: accepted.

## Context

Watching flights while the app is closed, syncing devices, playback and shared links need something that is always
running. It serves one person or household, on hardware they own, and an Android client should stay possible.

## Decision

- **Swift with Hummingbird**, in `Server/`, sharing `PaperplaneCore` with the app, so feeds, models and rate limits are
  written once. Hummingbird is the only outside dependency, and the app package stays free of them.
- **HTTP and JSON**, described in `Server/openapi.yaml`, with the version in the path.
- **Files instead of a database**: one JSON state file replaced atomically, and one-line-per-record files for history.
- **No queue**: a single loop decides what is due.
- **One bearer token**: no accounts or sign-up.
- **Host**: whatever the owner has. A container is provided; TLS is left to a proxy or a private network.

## Consequences

- State is readable and easy to back up, but every change rewrites the whole state file, and there is one writer.
  That suits hundreds of flights, not many users. Moving to SQLite would stay behind `Store`.
- `PaperplaneCore` has to keep building on Linux, which CI checks by building the container.
- A client other than the app must reproduce the sync rules from the API description.
- Sync goes through the server rather than CloudKit, which needs a paid developer account.
- Push notifications are not part of this: they need Apple's push service and a paid account.

## Alternatives

Vapor (larger than needed), Node or Python (the models and feed code would be written twice), PostgreSQL with a job
queue (more to run for one household).
