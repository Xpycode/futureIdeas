# Open & Go new project handoff

Prepared October 18, 2026. Build one personal Berlin public transport iPhone app combining the useful station-board work from DepTimes with the broader Open & Go concept. **Open & Go defines the daily experience: open the app and immediately see the connections relevant to me, including connections that work with my own transfer times.**

This is the starting brief for a new implementation project. It includes preserved source snapshots so the next session does not have to reconstruct earlier conversations. The original source documents remain historical evidence; the reconciled scope and explicit open choices below govern the new project.

## What I want

I want relevant BVG, S-Bahn and VBB regional transport information as soon as I open the app. Setup can take effort; routine daily use should require no taps. I should still be able to check any saved station manually.

Official planners can hide a connection I know I can make because their transfer times are too conservative. My app must let me save known route variants and use my own access walks, station transfers and final walks to compare them against the provider's suggestion.

The motivating example is a trip from Jannowitzbrücke: S7 via Ostkreuz followed by Bus 347 can beat the suggested alternative. The draft fixtures demonstrate a two-minute transfer catching a connection missed by a three-minute default. **The exact destination, stop sequence and real personal times still need my input; the synthetic example is not an approved real itinerary.**

This is for my personal use. No account, server or App Store release work is needed.

## How the two projects relate

| Area | DepTimes | Direction for the new app |
|---|---|---|
| Daily opening | Choose a pinned station and open its board | Open & Go home screen chooses relevant information automatically |
| Station boards | Search, pin, reorder, departures and arrivals | Retain as a secondary manual workflow and permission-free fallback |
| Personal routing | Outside its scope | Central feature: saved leg chains and personal walking/transfer times |
| Context | No location or calendar integration | Optional location and calendar improve ranking |
| Existing implementation | Models, client, pins, board cache and tests; placeholder UI | Reuse selected infrastructure after adapting it |
| Open & Go implementation | Separate draft | Pure Swift routing/ranking package, never compiled in the original session |

Treat this as one successor app. Do not execute the old DepTimes implementation plan unchanged or maintain two competing product scopes. Preserve the old projects as references; create implementation state and a dependency-aware plan in the new repository.

## Experience and scope

### Home screen

Show cached content immediately, then refresh in place. Refresh on every foreground entry, including return from the background. Independent data should load concurrently; routing uses the resulting location/calendar/transit inputs as they become available. A slow permission request or failed provider must not block the whole screen.

Order the sections as follows:

1. A matching shift starting within about two hours: route to the relevant workplace, showing when I need to leave.
2. A shift that just ended, or being near work: the best route home, when an upcoming shift is not taking priority.
3. Nearby departures within about 20 minutes, excluding departures I cannot reach using my walking time.
4. Saved destinations underneath, always available. Saved station boards remain directly accessible.

For each destination, compare custom variants and the provider suggestion by final arrival time. Show the winner with alternatives underneath. Show origin leave-by time, destination arrival, line, direction, delays, cancellations, platform where available and transfer slack. Flag transfers with less than one minute of slack. Permission-denied and empty/error states must remain useful.

The target is cached content immediately and fresh useful content in roughly two to three seconds on a good connection. Measure this; it is a target, not an established result.

### Personal routes and times

A destination may have multiple saved variants. Each variant is an ordered chain of boarding stop, line, direction stop and alighting stop. Setup must support stop search, line/direction selection and editing the chain.

Store access walk, egress walk, a global transfer default and overrides per station and line pair. The draft also supports one-sided overrides such as any line to Bus 347. Resolve exact pair before one-sided rule, station default, then global default; define deterministic precedence for equally specific rules. Reject invalid negative/non-finite times.

For every candidate, start with `now + accessWalk`. Resolve arrival at the alighting stop using the matching trip from an arrivals board, falling back to trip stopovers. The next leg must depart at or after arrival plus my transfer time. Add the final walk before comparing arrivals. Use predicted times when present; explicitly mark scheduled-only information. Cancelled services are ineligible for routing, even though manual boards can display them as cancelled.

Discovery may suggest and save line chains from provider journeys. **Do not assume lowering a router's minimum transfer time overrides its built-in station transfer times.** The October 17 research identifies this limitation; personal chaining is the mechanism for tighter transfers.

### Manual station boards

Keep search, unique pins, reorder/delete and a departures/arrivals switch. Rows show line, destination/origin, expected time, delay, cancellation, optional platform and plain-text remarks. Arrivals use `provenance`; departures use `direction`.

The original four stations are useful proposed initial pins, with IDs verified against the VBB host on October 2:

| Station | Historical VBB stop ID |
|---|---|
| Allee der Kosmonauten/Poelchaustr. | `900170019` |
| S Springpfuhl | `900171003` |
| U Voltastr. | `900007103` |
| S+U Gesundbrunnen | `900007102` |

Verify IDs on the selected provider. Distinguish first launch from a deliberately empty saved list. Do not reseed deleted pins or overwrite corrupt user settings.

### Calendar and permissions

Allow selecting a calendar or matching event titles by keywords such as DW/rbb. Use an event address when available; otherwise use the workplace tied to the keyword. Obtain EventKit full event access, with location and calendar permission optional. Process these inputs on device. A denied permission must leave saved destinations, route variants and station boards usable. Geocoding failures need an explicit fallback rather than an invented destination.

### Deferred

Widgets, Live Activities, notifications, watchOS, accounts, cloud sync, backend services, full GTFS/on-device routing, App Store polish and automatic provider fallback. Transitous/MOTIS is a later provider candidate. Per-station board filters are optional later work; the line/direction selection required for route variants is core setup functionality.

## Technical baseline and unresolved choices

Use Swift/SwiftUI, Observation, async/await and native iOS navigation. Keep routing, time lookup and ranking pure and independently testable. Keep network, persistence, location and calendar services separate from UI state. Use a single shared provider/request budget and main-actor observable UI state. Prefer no third-party runtime dependencies.

DepTimes has a user-confirmed iOS 26 minimum; the later Open & Go handoff proposes iOS 17+. **Proposed new-project default: iOS 26+, preserving the explicit earlier choice, pending confirmation.** The pure draft package's iOS 17/macOS 14 platform declarations do not decide the app's deployment target.

Use the working name Open & Go / repository name OpenAndGo. Bundle ID is unconfirmed; do not repurpose DepTimes' app identity or signing configuration automatically. Proposed destination folder is `/Users/sim/ProgrammingProjects/2-iOS/OpenAndGo`; it has not been created by this handoff.

DepTimes uses local JSON pins, previously confirmed by the user. Open & Go proposes SwiftData for richer destinations/routes/personal times plus a Codable response cache. Preserve JSON pins initially and choose one clear owner for each persisted model before implementation. Do not duplicate mutable state between JSON and SwiftData. Document schema/versioning and migrations in the new project.

## Reuse and source provenance

All paths in this table are relative to this handoff folder, so the folder can be moved intact.

| Source | What to use | Validation limits |
|---|---|---|
| [Original Open & Go brief](sources/futureideas-8dd975a/ideas/open-and-go/SPEC.md) | Full October 17 feature intent | Apply its linked API corrections and the reconciled choices here |
| [Draft core](sources/futureideas-8dd975a/ideas/open-and-go/OpenAndGoCore/README.md) | Models, endpoints, fetch plan, personal times, chainer, ranker, shift matcher and tests | Uncompiled; synthetic fixtures; correctness and concurrency integration unverified |
| [API investigation](sources/futureideas-8dd975a/research/2026-10-17-open-and-go-api-verification.md) | Upstream-source findings and open live questions | No live response capture in that session; recheck current behavior |
| [DepTimes specification](sources/deptimes/specs/deptimes-v1.md) | Board/pins/cache edge cases and acceptance detail | Old exclusions of routing, location and calendar do not apply to this successor |
| [DepTimes service sources](sources/deptimes/01_Project/DepTimes/Services/Contracts.swift) | VBBClient, JSONPinsStore, JSONBoardCache, service contracts and clocks in the same directory | Adapt to broader provider interface; no direct drop-in compatibility established |
| [DepTimes tests](sources/deptimes/01_Project/DepTimesTests/VBBClientTests.swift) | Request budget, 429 cooldown, cancellation, serialization and persistence regression cases | Historical suite; not rerun for this handoff |
| [DepTimes API evidence](sources/deptimes/docs/evidence/api/README.md) | Recorded October 2 JSON, wrappers, station IDs, provenance semantics | Historical VBB-host evidence, not proof of BVG-host compatibility |
| [DepTimes service verification](sources/deptimes/docs/verification/wave3-services.md) | Reported 43 tests passing and simulator build on October 3 | App remained a placeholder; device and product acceptance pending |

The Open & Go snapshot is byte-preserved from GitHub commit `8dd975ad6cc5dda4d6ca46b67ef604380499e7ba` in `Xpycode/futureIdeas`. The local FutureIdeas branch does not contain that commit; no pull, merge or branch switch was performed.

DepTimes files are a read-only copy from `/Users/sim/ProgrammingProjects/2-iOS/DepTimes`. That folder has no `.git` on this Mac; its exact Git revision and local modifications cannot be established. Its docs identify `https://github.com/Xpycode/DepTimes`, branch `feature/deptimes-v1`, as the implementation source. Compare with remote history before adopting code. Do not initialize or reset the old folder to repair this as part of the new app.

[SOURCE_MANIFEST.json](SOURCE_MANIFEST.json) lists SHA-256 hashes of all 71 included source files. This is a reference snapshot, not an assembled Xcode project. Original internal links may point to files outside the selected snapshot. Use this document's direct links as entry points.

## Integration requirements and risks

- Extend a provider abstraction to search, nearby, departures, arrivals, trips and journeys. DepTimes implements search and boards only; the draft core has endpoint builders, not a network provider. Reconcile duplicated models before wiring them together.
- Recheck host coverage, stop IDs, trip-ID matching between departure/arrival boards, trip stopovers, result truncation, rate limits and cache headers against live responses. Do not mix IDs or cached responses across hosts without validation. Implement conditional ETag behavior only against observed responses.
- The draft fetches a shared approximately 90-minute window per stop rather than querying each leg sequentially. Verify downstream legs and shift deadlines are covered, detect truncated results and extend windows as needed. Deduplicate only equivalent queries; different direction/time/product filters cannot silently share incomplete data.
- Keep cache freshness separate from provider realtime timestamps. Failed refreshes preserve the last successful timestamp and show saved/stale status. Expired departures must not appear catchable. DepTimes' 24-hour cache cap and 60-second freshness threshold are useful proposed defaults, not sufficient routing freshness rules by themselves.
- Reuse shared throttling/cooldown and cancellation semantics. Cancel foreground work on backgrounding; reject obsolete completions before UI publication or cache writes. Start with foreground-entry and manual refresh; if periodic polling is added, use one bounded loop for visible content rather than a timer per route.
- Review the chainer's greedy onward-leg selection for overtaking services, repeated stops/loops and multiple feasible paths. Review stop/platform equivalence: a related stop ID must not imply the same walking time or transfer location.
- Review shift leave-by advice for already-departed candidates and fetched windows shorter than the shift horizon. Fetch suitable timetable data or label estimates explicitly; do not promise a connection based only on extrapolating a previous journey duration.
- Keep synthetic regression fixtures alongside separately labelled recorded fixtures. New recordings have different times/trips; they should not silently replace a fixed synthetic scenario while retaining incompatible assertions. Inject the clock, including Europe/Berlin midnight and daylight-saving boundaries.

These are validation requirements, not a claim that every item is a confirmed defect.

## First work in the new project

1. Read this handoff, the original Open & Go spec, API correction note and DepTimes service verification. Read `/Users/sim/ProgrammingProjects/0-DIRECTIONS/__DIRECTIONS/commands/setup.md` completely before using Directions setup. Inspect the destination before creating files; preserve existing work.
2. Create an independent OpenAndGo repository/project with current Directions entry points, project state, a reconciled spec and implementation plan. Read shared guides from `/Users/sim/ProgrammingProjects/0-DIRECTIONS/__DIRECTIONS`; do not copy universal documentation. Keep this source bundle as provenance and copy only selected implementation files into the app.
3. Build and test the pure core first, recording actual compiler/test results and any fixes. Before builds/tests, read `/Users/sim/ProgrammingProjects/0-DIRECTIONS/__DIRECTIONS/34_testing.md` and inspect startup effects. Pure package tests can establish a baseline without controlling the desktop. Simulator/device launch, quit, clicks and keystrokes require explicit user permission.
4. Record live fixtures for the real S7 → 347 route, verify arrival matching and host compatibility, then define one provider/model contract and integrate reusable DepTimes networking/persistence behavior.
5. Prove one complete destination with two custom variants versus a provider journey before broad UI work. Add regression cases for personal transfers, missed/cancelled legs and stale responses.
6. Build cached-first home and manual station boards, then route setup, optional calendar/location ranking and discovery. Record device, permission-denied, accessibility and outage acceptance separately from unit tests.

No app build, test execution, device installation, repository creation outside FutureIdeas, commit or push was performed for this handoff. App implementation is the next project's work.

## Acceptance for the successor app

- Open/foreground shows relevant cached content immediately and refreshes automatically, with honest freshness/error states.
- A controlled two-minute-transfer scenario beats the provider suggestion where a three-minute transfer misses it; leave-by, arrival and slack are correct.
- Personal rule precedence, multiple legs, wrong direction, cancelled trips, missing trip matches and exhausted search windows are tested.
- Upcoming shift, return-home, nearby and saved-destination priorities behave as described. Leave-by advice uses a feasible upcoming connection or a visibly labelled estimate.
- Station search/pin/reorder/delete and departures/arrivals survive relaunch, retain optional-field/cancellation semantics and preserve corrupt settings.
- Denying either permission, having no saved destinations and provider outage yield useful recoverable states.
- Rapid station/route changes and foreground transitions cannot publish or cache superseded results; requests respect a shared budget and 429 cooldown.
- Unit/package checks, simulator build, live-provider checks and physical-iPhone acceptance are reported separately with actual evidence.

## Inputs to collect without blocking initial setup

Ask together when needed: home/work locations and calendar/keyword mapping; complete real route variants in each direction; personal walking and transfer times; shift arrival buffer (10 minutes is only a proposed default). Confirm iOS minimum and final bundle identity before committing app deployment/signing choices. Avoid storing personal addresses or calendar recordings in public fixtures.

Model fit for the next implementation work: deep capability with high reasoning for the routing/provider integration and refresh lifecycle. Current host model settings are not reliably visible.
