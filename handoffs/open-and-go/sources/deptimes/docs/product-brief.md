# DepTimes product brief

Source: [original handoff](../HANDOFF.md). Extracted on 2026-10-02. Historical setup brief. The current detailed behavior is in the [v1 specification](../specs/deptimes-v1.md).

## Goal and audience

A minimal personal iOS app for one user to check live Berlin public transport departures and arrivals at a handful of pinned stations. App Store distribution and promotional polish are outside the stated need.

## Core workflow

1. Open the ordered pinned station list.
2. Select a station and see departures, with a switch to arrivals.
3. Read line, destination/origin as appropriate, time remaining, delay, cancellation, and platform.
4. Pull to refresh; refresh automatically approximately every 30 seconds while visible.
5. Search for more stations and pin/reorder them; keep the list across launches.

## Initial station names

- Allee der Kosmonauten/Poelchaustr.
- S Springpfuhl
- U Voltastr.
- S+U Gesundbrunnen

Resolve and verify IDs from location search before creating seed data. Seeding must not duplicate or restore stations over a user's existing choices.

## API integration work

The handoff proposes `https://v6.vbb.transport.rest` and references its `/api.html` documentation. The setup initially left the following claims unverified. Follow-up [live API evidence](evidence/api/README.md) now verifies station IDs and board shapes; provider documentation confirms the limit. Fallback compatibility remains unverified.

- Location search: `/locations?query=<name>&results=5`.
- Departure board: `/stops/<id>/departures?duration=30`.
- Arrival board: `/stops/<id>/arrivals?duration=30`.
- Capture representative JSON before defining Codable models, including optional realtime timestamps, delays, platforms, cancellations, and remarks.
- The handoff expects a departures wrapper and `realtimeDataUpdatedAt`; independently verify arrivals and destination/origin semantics.
- The handoff reports no API key and a 100 requests/minute limit with burst 200. Recheck the documented policy before selecting retry/refresh behavior.
- `v6.bvg.transport.rest` is a candidate alternative, not an approved automatic fallback. Verify coverage and stop identifiers before relying on it.
- Static GTFS/offline timetables are optional later work.

## Scope to settle before implementation

| Choice | Setup position |
|---|---|
| Minimum iOS version | iOS 26, confirmed by the user on 2026-10-02. |
| Widgets | Deferred beyond v1 by the user: small/medium Home Screen and Lock Screen, configurable via AppIntent. |
| Line/direction filters | Deferred beyond v1 by the user. |
| Persistence | User confirmed simple local JSON storage. |
| Outage cache | User confirmed basic last-board cache with timestamp in v1. |
| App Group | Needed only if shared app/widget storage is selected. |

## Cases for the specification

Define loading, no matches, duplicate pins, an empty pinned list, an empty board, missing realtime data, cancelled trips, past departures, delayed responses, offline first launch, and stale cached data. Define refresh lifecycle and request cancellation when switching stations or backgrounding. Decide persistence and cache freshness rules before tests are specified.

## Next deliverable

The [specification](../specs/deptimes-v1.md) and [implementation plan](../IMPLEMENTATION_PLAN.md) are prepared for review. App execution has not started.
