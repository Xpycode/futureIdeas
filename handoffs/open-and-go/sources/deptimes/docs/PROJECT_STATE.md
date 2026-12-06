# Project State

## Identity
- **Project:** DepTimes — personal Berlin departures/arrivals app.
- **Platform:** iOS 26+, SwiftUI; lean v1, widgets and filters deferred. **Started:** 2026-10-02.

## Now
- **Phase:** Build — service layer in place. <!-- Phase changed: 2026-10-02 -->
- **Focus:** station/search state and board refresh lifecycle for the [v1 specification](../specs/deptimes-v1.md).
- **Next:** Wave 4 — implement station/search state and board refresh lifecycle.
- **Confirmed:** iOS 26, lean v1, local JSON pins, basic last-board cache.
- **Execution:** [plan](../IMPLEMENTATION_PLAN.md), Wave 4 / 4.1–4.2 ready; Wave 3 selected scope complete, awaiting continuation.

## Recent
- **2026-10-05:** saved Mac handoff; created a private GitHub repository and pushed both branches.
- **2026-10-03:** implemented transit client, pins and cache; independent review resolved; 43 unit tests and simulator build passed.
- **2026-10-03:** added shared models/service contracts; eight fixture tests and simulator builds passed.
- **2026-10-02:** created Xcode shell and shared scheme; app and both test bundles compile.
- **2026-10-02:** verified four station IDs and live departure/arrival shapes; saved raw evidence.

## Progress
- **Funnel:** Define scoped · Plan audited · Build in progress.
- **Implementation:** 5/14 tasks (36%); tracker 5/17 including deferred work (29%); separate physical-device gate E1 pending.

## Detail
- [API evidence](evidence/api/README.md) · [Original handoff](../HANDOFF.md)
- [Decisions](decisions.md) · [Tasks](TASKS.md) · [Session history](sessions/_index.md)

## Infrastructure
- Xcode 27.0 (27A266a), XcodeGen 2.46.0; available iPhone 17 Pro simulator on iOS 26.5.
- Project: `01_Project/DepTimes.xcodeproj`; identity `com.lucesumbrarum.DepTimes`, team `FDMSRXXN73`.
- Feature branch `feature/deptimes-v1`; private [GitHub origin](https://github.com/Xpycode/DepTimes). Simulator build and 43 unit tests validated; live integration/UI and device signing pending.

## Resume
- Before work on the other Mac: run `status arrive`, verify Git history and local tooling. Resume `feature/deptimes-v1` (default `main` is earlier); remote branches are pushed, destination sync still needs checking. See [handoff](sessions/2026-10-05.md).
- Wave 4 tasks 4.1–4.2 are ready; services and integration guidance are in the plan and [Wave 3 verification](verification/wave3-services.md).
- Share one transit client and store instance; serialize user edits explicitly. Suppress obsolete board results before cache writes.
- Preserve raw API samples. Arrivals use provenance, departures direction; seeds are verified.
- App still displays its placeholder; live smoke, UI acceptance and E1 remain pending.
- Model fit: deep capability + high reasoning for Wave 4 state/cancellation work and independent review.

*Last updated: 2026-10-05.*
