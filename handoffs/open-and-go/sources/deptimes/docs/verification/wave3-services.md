# Wave 3 service verification — 2026-10-03

Selected scope: tasks 3.1, 3.2 and 3.3. All three complete; the overall [plan](../../IMPLEMENTATION_PLAN.md) remains active.

## Automated evidence

Final run: 43 unit tests, 0 failures, iPhone 17 Pro / iOS 26.5. Xcode 27.0, Swift 6 language mode. No UI tests were selected.

| Suite | Tests | Evidence covered |
|---|---:|---|
| APIModelTests | 8 | Captured wrappers, optional fields, provenance, stable identity, serialization |
| VBBClientTests | 14 | Query/path encoding, stop filtering, 15-second request configuration, both boards, malformed/empty payloads, HTTP/transport errors, cancellation before/during requests, Retry-After seconds/date/fallback/zero/past, shared cooldown, rolling60 budget and concurrent admission |
| PinsStoreTests | 11 | Missing versus empty, order/relaunch, bundled offline seeds, corrupt/unsupported/duplicate preservation, save-before-load protection, injected read/write failure, real mkdir failure, retry and 100 ordered saves |
| BoardCacheTests | 10 | Timestamp/mode roundtrip, expiry/future boundary, corrupt/unsupported/mismatched disposal, latest/empty replacement, failed write preservation, station/orphan eviction, arbitrary IDs, load/save/evict clock races |

Commands from repository root:

```sh
xcodegen generate --spec 01_Project/project.yml
xcodebuild -project 01_Project/DepTimes.xcodeproj -scheme DepTimes -destination 'platform=iOS Simulator,id=BD70667E-C19F-4B22-8FB1-F2BC298074E3' -parallel-testing-enabled NO -derivedDataPath 04_Exports/DerivedData CODE_SIGNING_ALLOWED=NO -only-testing:DepTimesTests test
xcodebuild -project 01_Project/DepTimes.xcodeproj -scheme DepTimes -destination 'generic/platform=iOS Simulator' -derivedDataPath 04_Exports/DerivedData CODE_SIGNING_ALLOWED=NO build-for-testing
```

Both Xcode commands passed on final sources. A previous 41-test run passed before the encoding fix/new tests. The first final rerun failed to launch its test runner with Simulator `Busy`/preflight errors; no tests executed. Explicitly booting the verified simulator and disabling parallel testing recovered the run. No app-source workaround was made for that environment failure.

Ignored local logs: `04_Exports/wave3-verified-tests.log`, `wave3-final-build.log`; Xcode result bundles remain in DerivedData. The failed launch is retained in `wave3-final-tests.log`. All bundled seed IDs/names were compared with captured search evidence and handoff order. Test mutable storage uses unique temporary directories; only immutable seed resources come from the app bundle.

## Independent review

Two fresh-context task agents implemented client and pins in parallel. The coordinator implemented cache because the third fresh-agent slot was unavailable. A separate reviewer who did not implement these services reviewed all three; coordinator owned integration and serialized builds.

Resolved findings:

1. A cache load suspended on its clock could delete a newly saved snapshot as future-dated. Mutation tracking now resamples before reading; controlled-clock tests cover concurrent save and eviction.
2. A newer wrong-key document could suppress a valid cache save. Validate its station/mode before applying timestamp ordering; regression tests cover both mismatches.
3. Literal plus signs in search queries could become spaces under server form decoding. Encode them as `%2B`; the regression inspects the encoded query itself.

No unresolved material findings. The specific pending-429 versus suspended-admission interleaving was statically reviewed, not directly exercised. Concurrent request-budget admission and established cooldown across search/boards are exercised. Review agreement and passing tests do not establish every possible interleaving.

## Remaining acceptance and integration

- Production network traffic was not exercised. Transport uses injected responses; a timeout test injects URLError.timedOut and checks the 15-second request setting rather than waiting for an actual network timeout.
- Store actors serialize admitted transactions, but cannot determine semantic order for independent Tasks. Task4.1 must await ordered edits and test rapid UI actions.
- One shared client/store instance must be composed in task7.1. Task4.2 must reject obsolete board completions before publishing or caching. Unpin/cache coordination remains task7.1.
- The app still shows its placeholder. Live-provider smoke, actual user flows/accessibility, and physical-iPhone acceptance remain tasks8.1 and E1. No whole-product acceptance checkbox is closed by these service tests alone.
