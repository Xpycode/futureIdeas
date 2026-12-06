# Decisions

## 2026-10-02 — Repository layout and workflow

**Decision:** use Directions with Git at the DepTimes root, app code and Xcode files inside `01_Project/`, numbered design/screenshot/export folders, and project-specific docs in `docs/`.

**Reason:** the user requested proper setup including folder structure. This follows the shared iOS convention and keeps code and project history together. Universal workflow docs remain in the Directions master.

**Source preservation:** retain `HANDOFF.md` unchanged at the root and extract its requirements into `docs/product-brief.md`. There is no pre-existing code or documentation tree to migrate.

## 2026-10-02 — Product direction inherited from handoff

**Established:** personal iOS app, SwiftUI, live departures/arrivals, searchable and reorderable pinned stations, four initial station names, and local persistence.

**Proposed integration:** community VBB REST service. Live response shape, availability, station IDs, and limits still require verification.

**Not yet decided:** persistence implementation and cache scope. See the product brief; do not turn suggestions into settled decisions.

## 2026-10-02 — Planned app identity

**Convention:** project/display name `DepTimes`, bundle identifier `com.lucesumbrarum.DepTimes`, team `FDMSRXXN73`, and Swift 6.0 baseline, from the local Directions identity guide.

**Status:** documented for future project creation; no Xcode target, provisioning, or signing validation yet. Apply iOS settings only, not macOS-specific sandbox/notarization defaults.

## 2026-10-02 — User-confirmed v1 scope

**Decision:** target iOS 26.0 and keep v1 lean: pinned stations and departures/arrivals, with widgets and per-station line/direction filters deferred.

**Source:** explicit user answers during setup. Persistence and the handoff's cache-scope conflict remain to be resolved in the specification.

## 2026-10-02 — Basic caching and JSON storage confirmed

**Decision:** include a last-successful-board cache with a visible update timestamp in v1, and use simple local JSON storage for pins. The user explicitly accepted this proposal during discovery, resolving the handoff's cache-scope conflict.

**Implementation proposal:** Application Support for versioned pins, Caches for board snapshots; no database, cloud sync, or App Group. The detailed spec proposes 24-hour cache expiry and a 60-second freshness threshold; these specifics have not been separately approved.

## 2026-10-02 — Verified API contract and iOS UI

All four seed IDs were resolved through live station search; both board wrappers and arrival `provenance` were observed. [Evidence](evidence/api/README.md) retains raw JSON and provenance. No automated fallback provider is selected.

Use native SwiftUI controls and NavigationStack for the iOS interface. The global AppKit appearance guidance is macOS-specific; AppKit cannot be used by this iOS target. Use XcodeGen 2.46.0 for reproducible project generation and commit the generated project alongside its YAML source. This is a tooling choice, not a runtime dependency.

## 2026-10-03 — Shared model and service boundaries

**Context:** independent service implementations need a stable interface before Wave 3. Provider responses use different arrival/departure keys and realtime updates must not replace row identity.

**Decision:** use separate Decodable transport DTOs and Codable/Sendable domain snapshots, with explicit fetch/provider timestamps and structured stop/mode/trip/planned-date row IDs. Disambiguate duplicates by scheduled service labels and then provider order. Service protocols are async and Sendable; cancellation throws CancellationError, missing pins differ from saved empty pins, and corrupt pins throw storage errors.

**Alternatives:** direct DTO use in UI/cache would couple provider schema to persistence and presentation; trip-only IDs collide; treating storage errors as missing would risk unintended reseeding.

**Consequences:** Wave 3 implements the frozen signatures in the plan and Contracts.swift. Mapping preserves provider order; later presentation owns sorting/filtering. Indistinguishable scheduled duplicates have no stronger provider discriminator. Eight fixture tests verify mapping/identity/serialization; they do not establish network or file-store behavior.

## 2026-10-03 — Serialized service state and disposable cache

**Context:** Wave 3 introduces shared request throttling and file persistence before UI state exists. Pin corruption must never trigger reseeding; cache failures must not damage pins.

**Decision:** one actor per shared service. The client serializes clock/admission bookkeeping and applies a single rolling request budget and provider cooldown across endpoints. Pin read/validate/atomic-write transactions contain no suspension; bundled seeds are saved only for missing storage. The cache uses a dedicated directory with fixed-length SHA-256 station keys plus mode, atomic versioned snapshots and mutation tracking around clock suspension.

**Alternatives:** independent per-screen clients would bypass the common budget; reseeding after any load failure would destroy evidence; asynchronous file transactions with suspension between validation and write could reorder writes. Using raw station IDs as paths would permit separators or oversized filenames.

**Consequences:** composition must share instances, and UI models must submit ordered saves and suppress obsolete request results. Cache is disposable; unreadable pins stay intact and surface errors. Service tests use injected transport/clock and isolated real files; [verification](verification/wave3-services.md) records review fixes and remaining acceptance limits.
