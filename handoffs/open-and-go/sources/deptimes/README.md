# DepTimes

A personal SwiftUI iOS app for live departures and arrivals at pinned Berlin public transport stations.

## Status

The Xcode app shell and unit/UI test targets are created and compile for iOS Simulator. Shared models, transit client, pin storage, and board cache are implemented with 43 passing unit tests. The service layer is not yet wired into the placeholder UI. The original [handoff](HANDOFF.md) is preserved unchanged. See the [project state](docs/PROJECT_STATE.md) for the next step and the [product brief](docs/product-brief.md) for extracted requirements and open choices.

## Planned first version

- Seed four stations and support searching, pinning, and reordering additional stations.
- Show departures/arrivals with line, direction, time, delays, cancellations, and platform.
- Pull to refresh and refresh while visible, with clear failure and stale-data states.
- Persist the pinned station list locally.

The minimum deployment target is iOS 26. Widgets and line/direction filters are deferred beyond v1. Basic outage caching and local JSON pins are confirmed. [Live API evidence](docs/evidence/api/README.md) verifies the four seed IDs and both board shapes. The [specification](specs/deptimes-v1.md) and [implementation plan](IMPLEMENTATION_PLAN.md) are ready for review.

## Folder structure

```text
01_Project/
  DepTimes/
    App/              App entry point and composition
    Models/           Data models
    Services/         API access and persistence
    ViewModels/       UI state
    Views/            SwiftUI screens and components
    Resources/        App assets and bundled data
  DepTimesTests/      Unit tests and fixtures
  DepTimesUITests/    User-flow tests
02_Design/Exports/    Design sources and generated exports
03_Screenshots/       Screenshots
04_Exports/           Local builds and archives (contents ignored)
specs/                Reviewed feature specifications
docs/                 State, requirements, decisions, tasks, session history
```

The generated `DepTimes.xcodeproj` lives directly in `01_Project/`, alongside the source folder. Empty folders have `.gitkeep` files so cloning preserves the structure. Git belongs at this repository root.

## Development

Use `AGENTS.md` as the coding-agent entry point. Directions workflows use the shared master; universal guidance is not copied into this repository. `status`, `spec`, and `make-plan` are useful next commands.

Open `01_Project/DepTimes.xcodeproj` in Xcode and select the shared **DepTimes** scheme. The shell targets iPhone on iOS 26+; it currently shows a placeholder screen.

From the repository root:

```sh
xcodegen generate --spec 01_Project/project.yml
xcodebuild -project 01_Project/DepTimes.xcodeproj -scheme DepTimes -destination 'generic/platform=iOS Simulator' -derivedDataPath 04_Exports/DerivedData CODE_SIGNING_ALLOWED=NO build-for-testing
```

`project.yml` is the project configuration source; commit it and the regenerated project together. XcodeGen 2.46.0 and Xcode 27.0 were used for the verified build. Build products stay in ignored `04_Exports/DerivedData`.

Run the model and service tests:

```sh
xcodebuild -project 01_Project/DepTimes.xcodeproj -scheme DepTimes -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' -parallel-testing-enabled NO -derivedDataPath 04_Exports/DerivedData CODE_SIGNING_ALLOWED=NO -only-testing:DepTimesTests test
```

This unit-suite command passed 43 tests on 2026-10-03. See [Wave 3 verification](docs/verification/wave3-services.md) for review findings and validation limits. Remove the `-only-testing` option to include UI tests as later tasks add them. Device signing and installation remain unverified; automatic signing uses the Directions team identity. The app-icon asset slot is present but has no artwork yet.


The handoff proposes the community-operated `v6.vbb.transport.rest` API. This is a personal project, not an official BVG/VBB app.
