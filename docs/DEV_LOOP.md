# MF Sync — Dev Loop (TDD + eval)

Modeled on Iron Flow's three-tier loop. The eval tier is adapted: Iron Flow evals validate **LLM prompt outputs**; MF Sync evals validate **numeric reconstruction accuracy** of `MetricsEngine` against MacroFactor's own computed values. Same role (catch regressions in the non-unit-deterministic core behavior against ground truth), different mechanism (numeric vs LLM, free vs paid API, deterministic given fixtures).

```
inner (sub-second)        →  eval (accuracy)           →  gate (pre-commit + CI)
edit → swift test → fix      ./scripts/eval.sh             ./scripts/pre-commit
MFSyncKit unit tests         vs MF Quick Export golden     build app + run all tests
```

## Tier 1 — Inner loop (TDD on the pure core)
The engine is a SwiftPM package, so the red-green loop is instant (no simulator).
```bash
# red: write a failing test in Tests/MFSyncKitTests/
swift test --filter TrendWeightTests        # just the one suite
swift test                                   # whole package (<1s)
```
- Framework: **Swift Testing** (`@Test`, `#expect`) for new code.
- Pure functions only here — `MetricsEngine`, EWMA, regression, cut metrics. No HealthKit, no I/O.
- This is where TDD discipline applies: test first, implement to green.

## Tier 2 — Eval loop (reconstruction accuracy vs MacroFactor)
Run when engine math changes (α, window W, ρ, estimator). Validates: *does our reconstruction reproduce MacroFactor's expenditure + trend within tolerance?* — i.e., is the number good enough to trust on a cut.

```bash
./scripts/eval.sh        # loads golden fixtures, runs engine, prints scorecard, exits 0/1
```

**Ground truth:** a **MacroFactor Quick Export** CSV (columns include `expenditure`, `weight trend`, `scale weight`, `calories`). Checked into `Evals/fixtures/` (owner's own data).

**Eval case** = a date-ordered series of raw inputs `(date, kcal_in, scale_weight)` plus the expected `(mf_expenditure, mf_trend)` per day. Runner feeds raw inputs through `MetricsEngine`, compares to MF's columns, scores:

| Metric | Definition | Initial tolerance |
|---|---|---|
| trend max abs err | max_d \|trend_ours − mf_trend\| | ≤ 0.10 kg |
| expenditure MAE | mean_d \|E_ours − mf_exp\| (after warmup) | ≤ 100 kcal |
| expenditure bias | mean_d (E_ours − mf_exp) | \|bias\| ≤ 50 kcal |
| rate sign agreement | sign(slope_ours) == sign(mf slope) | 100% after warmup |

- **Warmup:** ignore first 14 days (estimator + glycogen/water noise). Logged, not silently dropped.
- Output: per-metric pass/fail + the error numbers + a `PASS/FAIL` summary line (mirrors Iron Flow's `N/N eval cases passed`).
- Tuning: adjust α / W / ρ to hit tolerances; the eval IS how we discover whether the simple estimator suffices or we need the Kalman upgrade.
- Deterministic + free (no API) — so it CAN run in pre-commit/CI once a golden exists, unlike Iron Flow's paid LLM evals.

## Tier 3 — Gate (pre-commit + CI)
`./scripts/pre-commit` (symlinked to `.git/hooks/pre-commit`), adapted from Iron Flow:
1. `swift test` (MFSyncKit unit) — must pass.
2. `./scripts/eval.sh` — if a golden fixture exists, must pass (else skip with notice).
3. Build the iOS app: `xcodebuild -scheme MFSync -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -quiet build`.
4. App unit tests (HealthKit/Sync) via xcodebuild, skipping any live/E2E suites.
5. Borrow Iron Flow's **smart flake detection**: on xcodebuild failure, re-run failed suite in isolation; treat pass-in-isolation as flake.

`scripts/test.sh` tiers (mirror Iron Flow):
- `unit` → `swift test` + app unit tests (~fast)
- `fast` → unit + critical app UI smoke
- `full` → everything incl. UI/E2E (pre-push)

**CI** (`.github/workflows/ci.yml`):
- Always: `swift test` on MFSyncKit (runs on any macOS/Linux runner) + `./scripts/eval.sh` (deterministic, no secrets needed once golden is committed).
- iOS xcodebuild job: gated on a runner with the right Xcode/sim (Iron Flow keeps this as pre-commit until hosted Xcode is available).

## When to add what
| You changed... | Add/run |
|---|---|
| Engine logic (EWMA, regression, metrics) | a unit test first (Tier 1) |
| Estimator parameters or a new estimator | re-run Tier 2 evals; re-tune tolerances |
| New golden export available | drop CSV in `Evals/fixtures/`, extend eval cases |
| HealthKit read / iCloud write / UI | app unit test + Tier 3 build |
