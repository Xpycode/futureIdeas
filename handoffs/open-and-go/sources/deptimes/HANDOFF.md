# Handoff: Personal Berlin Departures App (iOS)

## Goal
A minimal personal iOS app (SwiftUI) showing live departures/arrivals for a handful of pinned Berlin ÖPNV stations. Single user, no App Store polish needed. Home/Lock Screen widget is a strong nice-to-have.

## Data source
**v6.vbb.transport.rest** — community REST wrapper (by derhuerst) around the API behind the official VBB app.
- Base URL: `https://v6.vbb.transport.rest`
- JSON, no API key, CORS enabled, ETag/Cache-Control headers
- Rate limit: 100 req/min (burst 200)
- Includes realtime delays, cancellations, disruption remarks
- Docs: https://v6.vbb.transport.rest/api.html
- Volunteer-run, not official BVG/VBB → handle downtime gracefully (show last cached result + timestamp)
- Alternative/fallback: `v6.bvg.transport.rest` (same API shape); static VBB GTFS open data for offline schedules (optional, probably overkill)

### Endpoints needed
```
GET /locations?query=<name>&results=5        # station search → stop IDs
GET /stops/<id>/departures?duration=30        # optional: direction=<stopId>, results=, products filters
GET /stops/<id>/arrivals?duration=30
```
Verify the response shape with curl first, e.g.:
```
curl 'https://v6.vbb.transport.rest/locations?query=voltastr&results=3' -s | jq
curl 'https://v6.vbb.transport.rest/stops/<ID>/departures?duration=20' -s | jq
```
Expected v6 shape: departures wrapped in an object (`{ departures: [...], realtimeDataUpdatedAt }`). Relevant per-entry fields: `when`, `plannedWhen`, `delay` (seconds), `line.name`, `line.product`, `direction`, `platform`, `cancelled`, `remarks`. Confirm against real output before modelling Codable structs.

## Initial stations (resolve IDs via /locations first)
- Allee der Kosmonauten/Poelchaustr. (tram stop, Marzahn)
- S Springpfuhl
- U Voltastr.
- S+U Gesundbrunnen

More stations will be added later → stations must be addable in-app (search + pin), not hardcoded only. Seed the list with the four above.

## Suggested scope (v1)
- Station list (pinned, reorderable) → tap → departures list with line badge, direction, minutes until departure, delay highlight, cancelled state, platform
- Toggle departures/arrivals
- Optional per-station filter: lines and/or direction
- Pull to refresh + auto-refresh while visible (~30 s, stay well under rate limit)
- Persist pinned stations (SwiftData or simple JSON/UserDefaults; shared via App Group if widget is built)

## v2 / nice-to-have
- WidgetKit widget (small/medium + Lock Screen) for one pinned station, configurable via AppIntent
- Cache last response for offline/outage display

## Open decisions for the CLI session
- Widget in v1 or later
- Minimum iOS version
- Per-station line/direction filters needed from day one?
