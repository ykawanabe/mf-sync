# MF Sync — Dev Loop (TDD)

Two tiers: a fast inner TDD loop on the pure engine, and a pre-commit/CI gate that
also builds the app. There's no accuracy/eval tier anymore — MF Sync surfaces
MacroFactor's own logged nutrition out of Apple Health verbatim (a passthrough of
HealthKit's per-day sums), so there's nothing reconstructed to score against a
golden. Correctness lives entirely in the unit tests.

```
inner (sub-second)        →  gate (pre-commit + CI)
edit → swift test → fix      ./scripts/pre-commit
MFSyncKit unit tests         build app + run all tests
```

## Tier 1 — Inner loop (TDD on the pure core)
The engine is a SwiftPM package, so the red-green loop is instant (no simulator).
```bash
# red: write a failing test in Tests/MFSyncKitTests/
swift test --filter Decoding        # just the one suite
swift test                           # whole package (<1s)
```
- Framework: **Swift Testing** (`@Test`, `#expect`) for new code.
- Pure functions only here — `DayFileDecoder`, `MetricsEngine.intakeReview`. No HealthKit, no I/O.
- This is where TDD discipline applies: test first, implement to green.

## Tier 2 — Gate (pre-commit + CI)
`./scripts/pre-commit` (symlinked to `.git/hooks/pre-commit`):
1. `swift test` (MFSyncKit unit) — must pass.
2. `./scripts/eval.sh` — a no-op now (kept so the gate stays valid); prints a notice and exits 0.
3. Build the iOS app: `xcodebuild -scheme MFSync -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -quiet build`.
4. App unit tests (Sync round-trip) via xcodebuild.
5. **Smart flake detection**: on xcodebuild failure, re-run the failed suite in isolation; treat pass-in-isolation as a flake.

`scripts/test.sh` tiers:
- `unit` → `swift test` (~fast, no sim)
- `fast` → unit + iOS app build (simulator) [default]
- `full` → unit + app build + app tests

**CI** (`.github/workflows/ci.yml`):
- Always: `swift test` on MFSyncKit (runs on any macOS/Linux runner).
- iOS xcodebuild job: gated on a runner with the right Xcode/sim (kept as pre-commit-only until hosted Xcode is available).

## When to add what
| You changed... | Add/run |
|---|---|
| Engine logic (decoder, intake averages, protein floor) | a unit test first (Tier 1) |
| HealthKit read / iCloud write / UI | app unit test + Tier 2 build |
