# MF Sync

Self-contained context for any agent entering this repo. (Owner-specific context
lives in `CLAUDE.local.md`, which is gitignored.)

## What This Is

A native iOS app that reads MacroFactor nutrition and body weight out of Apple Health, then reconstructs the two values MacroFactor computes but doesn't sync — expenditure (TDEE) and trend weight — to power a cut review an agent can consume. No backend, no account, no network; data stays on device or in iCloud.

**Why this architecture:** MacroFactor killed third-party API access (Firebase App Check enforcement, May 2026, so every live client now `401`s) and has no official API. That leaves HealthKit as the only durable, no-extra-app path, and macOS has no HealthKit, so a native iOS app is the only way to read it with one permission.

## Tech Stack

- **Engine**: `MFSyncKit` — SwiftPM package, PURE (no HealthKit/UIKit). Models + `MetricsEngine` (trend EWMA, expenditure rolling-regression, cut metrics, PFC). Where TDD lives; `swift test` is sub-second.
- **App**: `MFSync` — thin SwiftUI iOS app (xcodegen). `HealthKitService` (read), `SyncService` (write JSON to iCloud), one "Enable Sync" button + dashboard. Depends on MFSyncKit.
- **CLI**: `mfsync` — reads the iCloud day-files → prints the cut review (`--json` for agents).
- **MCP**: `mcp/mf_sync_mcp.py` — a local stdio MCP server exposing the cut review as typed tools.
- **Tests**: Swift Testing. Eval tier = numeric accuracy harness vs a MacroFactor Quick Export golden.

## Project Structure

```
mf-sync/
├── CLAUDE.md                 # You are here (generic)
├── README.md                 # Setup + usage
├── docs/DEV_LOOP.md          # The TDD + eval loop
├── Package.swift             # MFSyncKit
├── Sources/MFSyncKit/        # pure engine
├── Sources/mfsync/           # CLI
├── Tests/MFSyncKitTests/     # unit tests (TDD)
├── Evals/fixtures/           # accuracy goldens (gitignored — personal data)
├── App/                      # thin iOS app (xcodegen: App/project.yml)
├── mcp/                      # local MCP server
├── scripts/{test.sh,eval.sh,pre-commit,install-hooks.sh}
└── .github/workflows/ci.yml
```

Gitignored / local-only: `CLAUDE.local.md` (owner context), `App/Signing.xcconfig` (team + bundle id), `Evals/fixtures/*.local.json` (personal goldens), `PLAN.md` / `research/` / `p0/` (private planning), `.mcp.json`.

## Dev Rules

1. **No network / no account.** All on-device or iCloud. Reconstruction runs locally.
2. **Test everything.** Engine functions are pure and unit-tested first (TDD). Run tests after every change.
3. **Evals gate the reconstruction.** The expenditure/trend estimator is scored against a MacroFactor Quick Export (ground truth) — see `docs/DEV_LOOP.md` Tier 2.
4. **Small files**, no force-unwraps, modern Swift only.
5. **Source-dedup weight** (e.g. Withings + MF both write `bodyMass`).
6. **Timezone matters** — bucket days by a fixed stats-TZ setting at the ingestion boundary.
7. **Read before you change.** Read the full file before editing.

## AI Development Flow

Tests are the source of truth: `swift test` (inner TDD) → `./scripts/eval.sh` (accuracy vs MF golden) → `./scripts/pre-commit` (build app + all tests + flake isolation) → CI.

## Commands

```bash
swift test                       # engine unit tests (fast)
swift test --filter TrendWeight  # one suite
swift run mfsync --target 64 --protein-floor 155   # day-files → cut review
swift run mfsync --json          # structured output (for agents)
./scripts/eval.sh                # accuracy evals vs MF Quick Export golden
./scripts/pre-commit             # full gate (engine + app build + tests)
# app build:
xcodebuild -scheme MFSync -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -quiet build
```

## Status

M0–M5 complete:
- **Engine** — `TrendWeight` (EWMA), `Expenditure` (rolling-regression TDEE), `CutMetrics` (rate / deficit / projection), calorie trend + PFC averages, `MetricsEngine.cutReview`. Handles sparse/irregular weight and incomplete (forgotten) intake logging.
- **App** — HealthKit read (energy/protein/carb/fat + bodyMass, source-dedup) → iCloud JSON, background delivery, dashboard.
- **CLI + local MCP** — read the day-files → cut review.

**Design: trend-first.** Trend weight, rate, and projection are the validated core. Expenditure is a *guarded* estimate (with a manual-MacroFactor-expenditure fallback) that self-suppresses when intake data is too incomplete to trust; it's never a hard product gate. MacroFactor's adaptive *targets* aren't synced to Apple Health, so they're a manual input.

## Setup

See `README.md` — copy `App/Signing.xcconfig.example` → `App/Signing.xcconfig`, set your team + bundle id, turn on MacroFactor → Apple Health, then `xcodegen generate` + build.
