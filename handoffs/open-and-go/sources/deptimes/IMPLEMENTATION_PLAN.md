# DepTimes v1 implementation plan

**Status:** Implementing — selected Wave 3 complete; tasks through Wave 3 validated. Wave 4 is ready for a subsequent execution request.
**Goal:** deliver the personal iOS 26 departure/arrival app in the [specification](specs/deptimes-v1.md).

## Acceptance and scope

All AC01–AC12 in the specification must be verified before v1 is complete. User-confirmed boundaries: iOS 26, lean pinned-station/board workflow, JSON storage, basic outage cache; widgets and filters deferred. The latest request authorized Wave 3; that selected scope is complete.

## Execution schedule and ownership

- The app shell is now implemented; remaining tasks describe the delta to a usable transit app.
- Use `commands/execute.md` through Directions for execution; this document does not itself authorize execution.
- Coordinator owns `01_Project/project.yml`, generated `DepTimes.xcodeproj`, shared schemes/resources, app composition, docs, Git, and the single build/simulator validation lane.
- Task owners below have exclusive source/test files; separate commits per task. Each task targets 15–30 minutes; split with preserved IDs if actual scope exceeds that.
- Sources are under `01_Project/DepTimes/`, tests under `01_Project/DepTimesTests/`, unless stated otherwise. Paths below are relative to these roots.
- Wave 1 establishes target configuration; wave 2 establishes interfaces before parallel consumers. Waves 3 and 4 contain disjoint owners. Integration is serial because shared state and app wiring converge there.
- Accepted interfaces after 2.1: `Station` (string ID/name), `BoardMode`, `BoardEntry`, `BoardSnapshot` (station, mode, entries, fetchedAt, provider timestamp), `TransitClient` async search/board calls, `PinsStore` async load/save, `BoardCache` async load/save/evict, and an injectable clock. Distinguish missing storage from corrupt storage and transport errors from cancellation. Freeze exact signatures at 2.1 before dispatch.

## Frozen interfaces after 2.1

Source of truth: `01_Project/DepTimes/Services/Contracts.swift` and `Models/`.

- `TransitClient`: `searchStations(query:) async throws -> [Station]`; `board(for:mode:) async throws -> BoardSnapshot`.
- `PinsStore`: `load() async throws -> PinsLoadResult` (`missing` versus `saved([Station])`); `save(_:) async throws`. Corrupt/unreadable storage throws and must be preserved.
- `BoardCache`: `load(stationID:mode:) async throws -> BoardSnapshot?`, `save(_:) async throws`, `evict(stationID:) async throws`, `evict(exceptStationIDs:) async throws` for startup orphan cleanup.
- `AppClock`: `now() async -> Date`, `sleep(for: Duration) async throws`. All protocols are Sendable; cancellation remains `CancellationError`, separate from `TransitError`/`StorageError`.
- Domain snapshots are Codable/Sendable and keep `fetchedAt` separate from `providerUpdatedAt`. DTO wrappers decode with ordinary `JSONDecoder`; their `snapshot(for:fetchedAt:)` mappings parse optional ISO dates and preserve provider row order. Presentation sorting/filtering remains task 5.2.
- Row IDs use stop, mode, trip, planned date and duplicate ordinal; scheduled/service labels order distinguishable duplicates, provider order breaks remaining ties. Realtime fields do not enter identity. Identical scheduled rows have no stronger provider discriminator.

## Wave 3 implementation handoff

- `VBBClient(session:clock:)` defaults to URLSession.shared and SystemAppClock; tests inject `transport:clock:`. Share one instance across search/boards for a single request budget and cooldown. Injected transports must honor request cancellation/timeout; the client also discards results after cancellation.
- `JSONPinsStore(fileURL:files:)` defaults to Application Support/DepTimes/pins.json. `load()` preserves missing semantics; concrete `loadOrSeed(bundle:)` commits bundled seeds only for missing storage. Protocol-based UI may use `bundledSeedStations(bundle:)` after `.missing`, then await `save` before reporting successful initialization. Use one store and ordered, awaited edits.
- `JSONBoardCache(directory:clock:write:)` requires an AppClock, defaults to Caches/DepTimes/Boards, uses SHA-256 station filenames plus mode, and rejects expired/future data on load. Mutation tracking protects load against writes/evictions while the injected clock suspends. The UI must suppress obsolete request completions before saving; unpin coordination belongs to task 7.1.
- [Wave 3 verification](docs/verification/wave3-services.md): 43 unit tests passed; independent review findings fixed. Services are not yet composed into the placeholder UI. Live-provider acceptance remains in 8.1; device acceptance remains E1.

## Backpressure commands

Run from repository root after 1.1 creates the project. Project generation, listing, and the stronger build-for-testing action passed for task 1.1. Model and service unit tests now run; see the Wave 3 evidence below.

```sh
xcodegen generate --spec 01_Project/project.yml
xcodebuild -project 01_Project/DepTimes.xcodeproj -scheme DepTimes -destination 'generic/platform=iOS Simulator' -derivedDataPath 04_Exports/DerivedData CODE_SIGNING_ALLOWED=NO build
xcodebuild -project 01_Project/DepTimes.xcodeproj -scheme DepTimes -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -derivedDataPath 04_Exports/DerivedData CODE_SIGNING_ALLOWED=NO test
```

Below, **Build** means the build command; **Test ClassName** means the test command with `-only-testing:DepTimesTests/ClassName`; **All tests** means the unfiltered test command. UI tests use `-only-testing:DepTimesUITests`. Recheck simulator availability at execution; use a verified replacement destination if needed. Serialize all builds/tests; do not run agents against the same DerivedData or simulator concurrently.

## Tasks

### Wave 1 — serial project foundation

- [x] **1.1 Create a buildable app shell and test targets.**
  - Depends on: none. External gates: none for simulator builds.
  - Owns: coordinator project files, `App/DepTimesApp.swift`, `App/AppRootView.swift`, `Resources/Assets.xcassets`, and initial target wiring; README/AGENTS commands.
  - Interface: shared DepTimes scheme, Swift 6, iOS 26.0, iPhone target, standard bundle/team identity, app/unit/UI targets.
  - Success: generated project is committed and opens; empty shell builds without device signing. Do not add feature code here.
  - Backpressure: generate, `xcodebuild -list -project 01_Project/DepTimes.xcodeproj`, Build. No tautological shell tests.

### Wave 2 — serial shared contracts

- [x] **2.1 Define domain/API models and service interfaces.**
  - Depends on: 1.1. External gates: none; captured live payloads already exist.
  - Owns: `Models/{Station,BoardMode,BoardEntry,BoardSnapshot,APIModels}.swift`, `Services/Contracts.swift`; `APIModelTests.swift`, `Fixtures/`.
  - Interface: exact contracts listed above, errors, cancellation, Sendable boundaries, stable row identity. Keep raw DTOs distinct from presentation.
  - Success: decode both captured wrappers, preserve provenance/direction distinction and optional values; synthetic cancellation/missing-date cases clearly labeled.
  - Backpressure: Test APIModelTests and Build; fixture clocks are fixed to sample dates, never wall-clock today.

### Wave 3 — independent service implementations

- [x] **3.1 Implement the transit client and request budget.**
  - Depends on: 2.1. External gates: none for fixture validation.
  - Owns: `Services/VBBClient.swift`, `VBBClientTests.swift`.
  - Interface: TransitClient; injectable URLSession/transport and clock; no persistence or UI mutation.
  - Success: URL encoding, station-only search, wrapper mapping, status/decoding errors, timeout/cancellation, rolling 60/minute budget and service-wide Retry-After cooldown are correct (AC02, AC04, AC10).
  - Backpressure: Test VBBClientTests with stub transport, including 429 seconds/date/missing headers and request exhaustion.

- [x] **3.2 Implement durable pin storage and first-run seeds.**
  - Depends on: 2.1. External gates: none.
  - Owns: `Services/JSONPinsStore.swift`, `Resources/SeedStations.json`, `PinsStoreTests.swift`.
  - Interface: PinsStore, versioned document with ordered unique IDs; atomically save serialized updates.
  - Success: AC01, AC03 persistence, AC11; verified seed IDs match evidence; saved empty is not first run; corrupt file preserved; disk failure surfaced.
  - Backpressure: Test PinsStoreTests using temporary directories, read-only/failing I/O injection, and rapid ordered writes.

- [x] **3.3 Implement bounded board caching.**
  - Depends on: 2.1. External gates: none.
  - Owns: `Services/JSONBoardCache.swift`, `BoardCacheTests.swift`.
  - Interface: BoardCache with station+mode key, explicit fetchedAt and provider timestamps; atomic files in Caches.
  - Success: AC08–AC09 storage; 24-hour expiry, corrupt cache disposal, mode isolation, station eviction, bounded latest snapshot.
  - Backpressure: Test BoardCacheTests with fixed clock, temporary storage, expiry boundaries, and failed writes.

### Wave 4 — independent UI state owners

- [ ] **4.1 Implement pinned-station and search state.**
  - Depends on: 3.1, 3.2. External gates: none.
  - Owns: `ViewModels/StationListModel.swift`, `ViewModels/StationSearchModel.swift`, `StationModelsTests.swift`.
  - Interface: observable main-actor states and async user actions; successful removal callback for later cache eviction wiring.
  - Success: AC01–AC03, AC11; debounce, stale-result suppression, no duplicate pins, transactional save error handling. Await saves in explicit user-edit order; independently spawned Tasks have no semantic ordering guarantee.
  - Backpressure: Test StationModelsTests with controlled query completions/clock/storage errors.

- [ ] **4.2 Implement board lifecycle and refresh state.**
  - Depends on: 3.1, 3.3. External gates: none.
  - Owns: `ViewModels/BoardModel.swift`, `BoardModelTests.swift`.
  - Interface: board state keyed by station+mode; activate/deactivate/refresh; fresh/cached/error status with timestamps.
  - Success: AC07–AC10; one in-flight request per active board; background cancellation; old completions ignored; empty success replaces previous board; failures preserve snapshot; freshness ages after 60 seconds.
  - Backpressure: Test BoardModelTests including rapid switching, cancellation and foreground cycles, cache failures, and cooldown interactions.

### Wave 5 — independent screen owners

- [ ] **5.1 Build station list and search screens.**
  - Depends on: 4.1. External gates: none.
  - Owns: `Views/StationListView.swift`, `Views/StationSearchView.swift`.
  - Interface: navigation selection emits Station; search uses injected model; no app-level service construction.
  - Success: proposed spec placement, edit/reorder/delete, Add/search, empty/loading/error and storage-retry states (AC01–AC03, AC11).
  - Backpressure: Build plus preview/simulator inspection with injected states once integration wiring exists; visual acceptance remains gated by 8.1.

- [ ] **5.2 Build board row presentation and its edge tests.**
  - Depends on: 2.1. External gates: none.
  - Owns: `Models/BoardPresentation.swift`, `Views/BoardRowView.swift`, `BoardPresentationTests.swift`.
  - Interface: mode-aware presentation from entry, now, and freshness; semantic accessible labels.
  - Success: AC04–AC06; stable sorting/identity, cancelled precedence, scheduled-only distinction, cached absolute times, plain-text remarks.
  - Backpressure: Test BoardPresentationTests for date boundaries, duplicates, missing fields, cancelled/null realtime; Build.

### Wave 6 — serial board screen

- [ ] **6.1 Build the board screen and lifecycle bindings.**
  - Depends on: 4.2, 5.2. External gates: none.
  - Owns: `Views/BoardView.swift`.
  - Interface: injected BoardModel, station/mode navigation, scene lifecycle activation.
  - Success: segmented mode, list, pull-to-refresh, saved-data/error banner, timestamps, empty state; route/scene changes call correct lifecycle methods.
  - Backpressure: Build and Test BoardModelTests; visual checks at 8.1.

### Wave 7 — serial app integration

- [ ] **7.1 Wire production services, navigation, and cache eviction.**
  - Depends on: 5.1, 6.1, 3.3. External gates: none for fixture integration.
  - Owns: coordinator `App/` composition, project resources, `AppIntegrationTests.swift`, UI fixture-launch configuration.
  - Interface: a single shared service graph, injected test mode, production network by default.
  - Success: complete search → pin → board flow; unpin evicts corresponding cache without corrupting pins; startup prunes orphan cache entries; no duplicate service clocks/pollers.
  - Backpressure: Build, Test AppIntegrationTests, All tests. Failed cache eviction is recoverable by next startup pruning.

### Wave 8 — independent acceptance and review, serialized simulator use

- [ ] **8.1 Verify user flows in Simulator.**
  - Depends on: 7.1. External gates: available simulator; live provider only gates the live smoke result.
  - Owns: `01_Project/DepTimesUITests/DepTimesFlowTests.swift`, `docs/verification/v1-acceptance.md`, screenshots under `03_Screenshots/`.
  - Success: AC01–AC12 simulator coverage with controlled fixture launch: search, pins, reorder, relaunch, both boards, outage cache, empty/error, foreground cycling, large text and VoiceOver inspection. Separately smoke-test live boards for all four seeds.
  - Backpressure: UI test command, recorded manual Simulator steps/screenshots, and live evidence. Missing live access does not waive live verification; fixture work can continue.

- [ ] **8.2 Independently review concurrency and persistence.**
  - Depends on: 7.1. External gates: none.
  - Owns: `docs/verification/v1-review.md`; return fixes to owning tasks/coordinator, no overlapping edits.
  - Success: independent review of cancellation races, UI actor use, seeding/corruption safety, atomic writes, rate budget, cache truthfulness; material findings resolved.
  - Backpressure: review against AC01–AC11; rerun affected tests and All tests after integrated fixes. Passing tests alone do not establish manual acceptance.

### Wave 9 — serial closeout

- [ ] **9.1 Reconcile validation and prepare device handoff.**
  - Depends on: 8.1, 8.2. External gates: none for documentation; E1 remains separate.
  - Owns: README, AGENTS validation commands, spec checkboxes with evidence, state/tasks/session docs.
  - Success: reproducible build/test instructions, actual results, remaining device limitations, and no false completion claim.
  - Backpressure: All tests if review changed code since last full run; `git diff --check`; local-link validation. If unchanged, reuse recorded successful suite instead of rerunning it.

## External checks

- [ ] **E1 Physical iPhone acceptance.**
  - Depends on: 9.1. Requires: user's iOS 26+ device, signing/provisioning and device access.
  - Owns: physical-device section of `docs/verification/v1-acceptance.md`.
  - Gates: actual device installation/usability and overall v1 completion; not simulator implementation tasks.
  - Verify: install, all four live boards, search/pin/reorder/relaunch, airplane-mode cache, active/background transitions, Dynamic Type and VoiceOver. Record OS/device and outcome.
  - While unavailable: complete app code, Simulator verification, review, documentation; label physical-device acceptance pending.

## Schedule audit

14 tasks across nine waves, plus E1. Every prerequisite references an earlier wave; no cycles or same-wave dependencies. Wave 3, 4, 5, and 8 owners are disjoint. Shared project generation, builds, Git, integration edits, and device use remain coordinator-serialized. 5.2 only depends on 2.1 and may run early if execution capacity permits; wave placement is a batching choice, not an added prerequisite.

## Operational learnings

- API response samples and seed IDs were verified before model design.
- Xcode 27.0 (27A266a), XcodeGen 2.46.0, iPhone 17 Pro/iOS 26.5 simulator are available on this Mac. Sandbox access initially hid CoreSimulator; elevated inspection succeeded.

## Blocked tasks

No blocker for Wave 4 tasks 4.1–4.2. E1 still needs device/signing verification. Selected Wave 3 is complete; the rest of the plan remains open.

## Execution log

| Wave/tasks | Assignments or serial reason | Validation/evidence | Commit/exception | Remaining gates/next |
|---|---|---|---|---|

| 1 / 1.1 | Coordinator serial: shared Xcode generation and app composition | xcodegen deterministic; xcodebuild -list; build-for-testing succeeded; bundle plist/product checks passed | Scoped local task commit; see Git history | Selected task complete; 2.1 ready; device acceptance E1 remains |

| 2 / 2.1 | Fresh-context agent owns models/contracts/fixtures/tests; coordinator reviews, wires resources, generates project and serializes validation | 8 APIModelTests passed on iPhone 17 Pro/iOS 26.5; README build-for-testing and generic app Build passed; captured fixture bytes match evidence; [session](docs/sessions/2026-10-03.md) | Scoped local task commit; see Git history | Selected scope complete; 3.1–3.3 ready; E1 pending |

| 3 / 3.1 | Fresh-context transit agent; coordinator integrates/tests; independent reviewer | 14 client tests, including URL encoding, shared budget, cooldown, in-flight cancellation; [evidence](docs/verification/wave3-services.md) | `6657967` with project registration | 4.1/4.2 prerequisites satisfied |
| 3 / 3.2 | Fresh-context pins agent in parallel; independent reviewer | 11 pin tests, verified bundled seeds, real temporary-file writes and injected failure preservation | `89c972e` with project registration | UI must serialize user edits in 4.1; E1 pending |
| 3 / 3.3 | Coordinator implements cache because third fresh-agent slot was unavailable; separate independent reviewer | 10 cache tests; both review findings fixed; final combined 43 tests and README build passed | `18149ea` with project registration | Selected scope complete; 4.1–4.2 ready; plan and E1 remain open |
