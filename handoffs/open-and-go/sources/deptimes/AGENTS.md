# DepTimes — Codex Instructions

## Project Context

- Purpose: a minimal personal iOS app showing live Berlin departures and arrivals for pinned stations.
- Stack: Swift and SwiftUI; intended Swift baseline 6.0. Minimum deployment target: iOS 26.0.
- Source home: `01_Project/DepTimes/`; Xcode project belongs at `01_Project/DepTimes.xcodeproj`.
- Project source: `01_Project/project.yml`; regenerate with `xcodegen generate --spec 01_Project/project.yml` and commit the generated Xcode project too.
- Shared scheme: `DepTimes`. Verified app/test-bundle build command is in README. The model/service unit-test command is in README; lint is not configured.

## Instruction Ownership

- `AGENTS.md` is the Codex entry point. If a Claude entry point is added later, keep stable facts aligned and tool behavior separate.
- Keep changing state in `docs/PROJECT_STATE.md`, work in `IMPLEMENTATION_PLAN.md`, and requirements in `specs/`.
- Preserve `HANDOFF.md` as the original input; record clarifications in project documentation.

## Directions Workflow

- Use the globally installed `directions` skill for Directions commands and execution of approved plans.
- Current state: `docs/PROJECT_STATE.md`; deferred work: `docs/TASKS.md`; choices: `docs/decisions.md`; history: `docs/sessions/`.
- Read universal guidance and command procedures from the Directions master on demand. Never copy them into this project.
- Use local feature branches for application changes and local commits; no PR ceremony by default.

## Project Rules

- Keep all app source, Xcode targets, resources, and tests inside `01_Project/`.
- This is an iOS target: use native SwiftUI controls and NavigationStack; macOS AppKit wrapper conventions do not apply.
- API samples and verified station IDs live in `docs/evidence/api/`; arrivals use `provenance`, departures use `direction`.
- Resolve seed station IDs through the API; do not invent IDs or make the seed list the only stations users can use.
- Verify real API response shapes before creating Codable models. Treat missing realtime fields, cancellations, empty boards, and failed requests explicitly.
- Keep transport and persistence separate from views. Keep observable UI state on the main actor and avoid blocking network work on it.
- Refresh only while the relevant UI is active; avoid duplicate timers and overlapping requests. Respect verified service limits.
- Clearly distinguish cached results from fresh data. Never label failed refreshes as successful updates.
- Device signing configuration is machine-specific; do not commit private signing material or local xcconfig overrides.

## Validation

- For setup/docs: check local Markdown links, folder placement, ignore behavior, and `git diff --check`.
- For app changes: run the README build command and relevant tests, then verify affected user flows. Record actual results and limitations. Run behavioral tests explicitly; compilation alone is not a test pass.
- Keep generated builds in ignored output locations. Do not claim runtime behavior based only on this scaffold.


<!-- DIRECTIONS-PROJECT:START -->
## Shared Directions workflow

- **Local master:** `/Users/sim/ProgrammingProjects/0-DIRECTIONS/__DIRECTIONS`.
- For Directions commands, use the installed Directions skill in Codex or read the master's
  `commands/<name>.md` completely. Slashless forms work too. Approved-plan continuation uses
  `commands/execute.md`; status alone does not authorize execution.
- Resolve shared `reference/...` from that master. Read universal guidance there on demand;
  use the relevant host global template's routing section if global guidance is unavailable.
  Report a missing master instead of using copied universal guides.
- This section supersedes older generic Directions workflow, copied-guide loading, automatic
  app-control and PR-ceremony instructions in this file. Preserve project-specific architecture,
  build commands, security constraints and product requirements above.
- Retained numbered guides in `docs/` are legacy references, not workflow authority. Preserve
  their project-specific additions; consult them only for relevant historical/project evidence.
- Preserve existing state, selected plans, open gates and session history. Legacy task/state
  reconciliation is separate work; never mark a manual gate complete from an old checkbox.
- Before builds/tests, read the master's `34_testing.md` and inspect startup effects. Desktop/app
  control requires explicit user permission; older automatic quit/launch instructions do not grant it.
  Give full absolute paths for user-operated file/app steps. Preserve dirty work and user limits.
<!-- DIRECTIONS-PROJECT:END -->
