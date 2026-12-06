# DepTimes v1 specification

**Status:** Review — user confirmed core scope, iOS 26, basic cache, and JSON storage; detailed behavior below is proposed for implementation.
**Created / updated:** 2026-10-02

## Problem and users

One user needs a quick view of upcoming Berlin public transport at a few frequently used stations. Existing transport apps provide broader trip-planning functions; the user's exact current app is unspecified and does not gate this lean board workflow.

## Scope and proposed solution

An iOS 26+ SwiftUI app with a reorderable pinned-station list, station search, departure/arrival boards, foreground refresh, and a small last-successful-response cache. Use the four verified stations in the [API evidence](../docs/evidence/api/README.md), in the handoff order. No sign-in or location permission.

### Screens and user flow

1. `StationListView`: NavigationStack, saved station rows, Add toolbar action opening search, Edit for reorder/delete, and an empty-list Add action.
2. `StationSearchView`: sheet with search field, results, loading/empty/error states, and Done; selecting a result pins it once. Pinned results are marked and cannot duplicate a pin.
3. `BoardView`: station title, segmented Departures/Arrivals selector, list of board rows, last-successful-update text, pull-to-refresh and a Retry action on failure.
4. Each row shows line badge, To/From label, expected time/minutes, positive delay, explicit cancellation, optional platform, and available plain-text disruption remarks. Errors and cancellation never rely only on color.

No primary split-view sidebar. Native iOS SwiftUI controls apply; the shared AppKit wrapper rule concerns macOS and cannot apply to this iOS target. Use semantic system styles, Dynamic Type, VoiceOver labels, and light/dark support; no custom design system needed.

## Acceptance criteria

Unchecked means unverified; IDs map to plan tasks.

- [ ] **AC01 Seeds:** Given no saved pin file, when first launched even offline, then the four verified seeds appear in order. Given a saved empty list, when relaunched, then it stays empty.
- [ ] **AC02 Search:** Given at least two trimmed characters, when typing pauses 350 ms, then stop results load; stale responses from earlier queries cannot replace current results. Blank/short input sends no request. No matches and request failures have distinct states.
- [ ] **AC03 Pins:** Given search results or saved pins, when pinning, deleting, or reordering, then IDs are unique and the exact new order survives relaunch. A failed save is visible and does not falsely report success.
- [ ] **AC04 Boards:** Given a station, when a board loads, then the next 30 minutes (at most 40 results) are sorted by effective time. Departures use direction; arrivals use provenance. Missing labels get a neutral placeholder, never the wrong travel direction.
- [ ] **AC05 Times:** Given a valid predicted time, when rendering, then use it; otherwise use planned time and identify scheduled-only data. Show “Due” for 0–59 seconds, floor minutes for 60+ seconds, and clock time alongside. No negative countdowns: omit elapsed non-cancelled rows. A cancelled row uses planned time, says “Cancelled,” and has no live countdown.
- [ ] **AC06 Optional data:** Given missing platform/delay/remarks or an unknown product, when rendering, then the board still works. Positive delays of at least 60 seconds show whole delayed minutes; smaller positive delays say “<1 min late.” An explicit cancellation dominates delay styling. Missing both dates shows “Time unavailable.”
- [ ] **AC07 Refresh:** Given an active visible board, when opened or pulled to refresh, then a request starts unless one for that board is already in flight. After completion, periodic refresh waits about 30 seconds; backgrounding or leaving cancels the loop and in-flight work. Returning refreshes once. Station/mode changes cannot publish results into the wrong board.
- [ ] **AC08 Cache:** Given a successful fetch, when connectivity later fails or the app relaunches offline, then the matching station+mode cache appears with its original last-updated timestamp and an explicit saved-data indicator. Cached rows show saved absolute times, not a live countdown. Failed fetches never advance the timestamp or overwrite good cache data.
- [ ] **AC09 Cache limits:** Given a cache older than 24 hours, when opening a board, then discard it and show retry/no-current-data state. Cache at most one latest board per pinned station and mode; unpinning evicts its cache. Corrupt cache is disposable and cannot damage pins.
- [ ] **AC10 Empty/error:** Given a successful empty response, when shown, then say no services within the next 30 minutes. Given offline first fetch, HTTP failure, or malformed payload with no cache, then show a recoverable error, not an empty success. HTTP 429 respects Retry-After (seconds or date); without it, wait 60 seconds before automatic retry. Manual refresh cannot bypass this cooldown.
- [ ] **AC11 Persistence safety:** Given unreadable/corrupt saved pins, when launching, then preserve the original file, show a storage error, and offer retry. Never silently reset/reseed or overwrite it. Writes are atomic and serialized; rapid edits cannot persist an older snapshot over a newer one.
- [ ] **AC12 Access and operation:** Given an iOS 26+ iPhone, when navigating with large text or VoiceOver, then station names, line, direction, time, cancellation, and actions remain usable. Relaunch, airplane-mode cache, mode switching, and foreground/background refresh pass the recorded acceptance walkthrough.

## Technical considerations and boundaries

- Swift 6, SwiftUI, Foundation URLSession async/await; no third-party runtime dependencies. XcodeGen is local build tooling, not an app dependency.
- `@MainActor @Observable` UI models; actor-isolated API and file stores. Protocol-injected clients and clocks enable deterministic tests.
- Model stop IDs as strings. Decode optional realtime fields tolerantly; ignore unknown keys. Root wrapper/schema failures are errors, not empty boards. Never use `tripId` alone as row identity: combine stop, mode, trip and planned timestamp and resolve duplicates deterministically.
- API policy and observed shapes: [evidence](../docs/evidence/api/README.md). Use URLComponents for queries. Search excludes addresses and POIs. Use a 15-second request timeout; no busy retry loop or background fetch.
- Guard requests with an app-wide rolling budget of 60 starts/minute, below the documented service limit; apply service-wide 429 cooldown. Only the visible board polls, not every pin. Debounce search and cancel obsolete requests.
- Versioned `pins.json` under Application Support; cache JSON under Caches, keyed by station ID and mode. Missing pins file differs from an empty/corrupt file. Simple local storage, no App Group or cloud sync in v1.
- Cache envelope contains fetched-at time separately from provider realtime timestamp. Fresh countdowns become saved-time display after 60 seconds without a successful fetch. HTTP or decoding failures keep the last successful data but make its stale status visible immediately.
- Store data in the app sandbox; no credentials, analytics, user file imports, or location access. Render remarks as text; do not interpret arbitrary API HTML.
- Identity: `com.lucesumbrarum.DepTimes`, team `FDMSRXXN73`, automatic signing; verify provisioning on the build Mac before claiming device installation.

## Out of scope

Widgets/AppIntent/App Groups, station line/direction filters, journey planning, maps, GPS, notifications, watchOS, accounts, sync, GTFS offline timetables, automatic BVG fallback, App Store release work, and custom branding.

## Open questions and gates

No unresolved product choice blocks the draft plan. The 24-hour cache cap, 60-second freshness threshold, English UI with provider station names, and precise row/refresh rules are implementation proposals for review. Physical-device signing and user acceptance remain external gates; simulator validation cannot establish either.

## Related

[Handoff](../HANDOFF.md) · [Decisions](../docs/decisions.md) · [Plan](../IMPLEMENTATION_PLAN.md)
