# MF Sync

Self-contained context for any agent entering this repo. (Owner-specific context
lives in `CLAUDE.local.md`, which is gitignored.)

## What This Is

A native iOS app that reads your **MacroFactor food log** (energy + protein/carb/fat per day) out of Apple Health and surfaces it as a per-day list — on the phone, on the command line, and as an MCP tool an agent can call. It writes one tiny JSON file per day to iCloud so a Mac (or an agent) can read it back. No backend, no account, no network; data stays on device or in iCloud.

Body weight is intentionally **out of scope** — it's read from a dedicated scale source (e.g. the Withings app / API), not from here. MF Sync's durable niche is the *food* data: MacroFactor's logged nutrition, which has no other programmatic path out.

**Why this architecture:** MacroFactor killed third-party API access (Firebase App Check enforcement, May 2026, so every live client now `401`s) and has no official API. That leaves HealthKit as the only durable, no-extra-app path to the food log, and macOS has no HealthKit, so a native iOS app is the only way to read it with one permission.

## Tech Stack

- **Engine**: `MFSyncKit` — SwiftPM package, PURE (no HealthKit/UIKit). `DailyRecord` + `DayFileDecoder` (data contract) + `MetricsEngine.intakeReview` (recent calorie/PFC averages + protein-floor status). Where TDD lives; `swift test` is sub-second.
- **App**: `MFSync` — thin SwiftUI iOS app (xcodegen). `HealthKitService` (read nutrition), `SyncService` (write + read JSON in iCloud), one "Enable Sync" button + a per-day food list (`DailyList`) restored on launch. Depends on MFSyncKit.
- **CLI**: `mfsync` — reads the iCloud day-files → prints the intake review (`--json` for agents).
- **MCP**: `mcp/mf_sync_mcp.py` — a local stdio MCP server exposing `intake_review` + `recent_day_files` as typed tools.
- **Tests**: Swift Testing (engine unit tests + app `SyncService` round-trip).

## Project Structure

```
mf-sync/
├── CLAUDE.md                 # You are here (generic)
├── README.md                 # Setup + usage
├── docs/DEV_LOOP.md          # The TDD loop
├── Package.swift             # MFSyncKit
├── Sources/MFSyncKit/        # pure engine (Models, DayFileDecoder, MetricsEngine)
├── Sources/mfsync/           # CLI
├── Tests/MFSyncKitTests/     # unit tests (TDD)
├── App/                      # thin iOS app (xcodegen: App/project.yml)
├── mcp/                      # local MCP server
├── scripts/{test.sh,eval.sh,pre-commit,install-hooks.sh}
└── .github/workflows/ci.yml
```

Gitignored / local-only: `CLAUDE.local.md` (owner context), `App/Signing.xcconfig` (team + bundle id), `PLAN.md` / `research/` / `p0/` (private planning), `.mcp.json`.

## Dev Rules

1. **No network / no account.** All on-device or iCloud.
2. **Test everything.** Engine functions are pure and unit-tested first (TDD). Run tests after every change.
3. **No body weight.** Nutrition only; weight lives in a separate scale source.
4. **Small files**, no force-unwraps, modern Swift only.
5. **Timezone matters** — bucket days by a fixed stats-TZ setting at the ingestion boundary.
6. **Read before you change.** Read the full file before editing.

## AI Development Flow

Tests are the source of truth: `swift test` (inner TDD) → `./scripts/pre-commit` (build app + all tests + flake isolation) → CI.

## Commands

```bash
swift test                       # engine unit tests (fast)
swift test --filter Decoding     # one suite
swift run mfsync --protein-floor 155   # day-files → intake review
swift run mfsync --json          # structured output (for agents)
./scripts/pre-commit             # full gate (engine + app build + tests)
# app build:
xcodebuild -scheme MFSync -destination 'platform=iOS Simulator,name=iPhone 17 Pro' -quiet build
```

## Status

Working end-to-end:
- **Engine** — `MetricsEngine.intakeReview`: recent calorie + PFC averages over fully-logged days, protein-floor status. Handles incomplete (forgotten) intake logging.
- **App** — HealthKit read (energy/protein/carb/fat) → iCloud JSON, background delivery, a per-day food list restored from iCloud on launch.
- **CLI + local MCP** — read the day-files → intake review.

**Design: food-only.** The app surfaces MacroFactor's logged nutrition out of Apple Health and nothing more — a faithful passthrough. Body weight, trend, rate, and projection were removed (commit history); read weight from Withings. MacroFactor's adaptive *targets* aren't synced to Apple Health, so the protein floor is a manual input.

## Setup

See `README.md` — copy `App/Signing.xcconfig.example` → `App/Signing.xcconfig`, set your team + bundle id, turn on MacroFactor → Apple Health, then `xcodegen generate` + build.
