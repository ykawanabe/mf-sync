# MF Sync

Reconstruct **MacroFactor**'s two computed-but-unsynced numbers — **expenditure (TDEE)** and **trend weight** — from the nutrition + body-weight data MacroFactor writes into **Apple Health**, on device, with no API and no extra apps. Surfaces a weekly cut review on the phone, on the command line, and as an MCP tool for AI agents.

## Why

MacroFactor has no public API, and in May 2026 it enforced Firebase App Check, so every third-party client now gets `401`. The only durable, no-extra-app path to your data is **HealthKit** — and macOS has no HealthKit. So the producer is a small native iOS app: it reads Health on device and writes one tiny JSON file per day to iCloud, where a Mac (or an agent) reads it back and reconstructs the metrics MacroFactor doesn't export.

```
iPhone:  MacroFactor → Apple Health → [MFSync app] → iCloud (one JSON/day)
Mac:     iCloud files → MFSyncKit (engine) → cut review  (CLI · MCP · agent)
```

What Apple Health carries: calories, protein/carb/fat, body weight. What it does **not**: MacroFactor's *expenditure* and *trend weight* (reconstructed here via EWMA + a CICO energy-balance regression), and its *adaptive targets* (not synced — a manual input).

## Components

- **`MFSyncKit`** — pure SwiftPM engine (no HealthKit/UIKit): trend EWMA, rolling-regression expenditure, cut metrics (rate / deficit / projection), calorie + PFC averages. Fully unit-tested.
- **`MFSync`** — thin SwiftUI iOS app (xcodegen): reads Health → writes per-day JSON to its iCloud container, background-delivery refresh, a dashboard.
- **`mfsync`** — CLI: reads the day-files → prints the cut review (`--json` for agents).
- **`mcp/mf_sync_mcp.py`** — a local stdio MCP server exposing the cut review as typed tools.

## Design

**Trend-first.** Trend weight + rate + projection are the validated core. **Expenditure is a *guarded* estimate**: it self-suppresses when intake logging is incomplete (forgotten days), and you can supply MacroFactor's own expenditure number instead (`--expenditure`). It's never a hard gate.

## Requirements

- macOS with Xcode (Swift 6 toolchain), an iOS device for the producer app.
- [`xcodegen`](https://github.com/yonsm/XcodeGen) (`brew install xcodegen`).
- A MacroFactor account exporting to Apple Health; a paid Apple Developer account if you want the iCloud container on device.

## Setup

```bash
# 1. Engine — runs anywhere, no setup:
swift test

# 2. The iOS app:
cp App/Signing.xcconfig.example App/Signing.xcconfig   # set DEVELOPMENT_TEAM + a unique bundle id
( cd App && xcodegen generate )
open App/MFSync.xcodeproj
#   In Xcode: add the iCloud + HealthKit (Background Delivery) capabilities, run on device.
#   On the phone: MacroFactor → Integrations → Apple Health (on); tap "Enable Sync", grant Health.
```

The app's iCloud container syncs to your Mac. The CLI finds it automatically:

```bash
swift run mfsync --target 64 --protein-floor 155     # human-readable cut review
swift run mfsync --json                               # structured (for agents)
# override the data dir with MFSYNC_DIR=/path, or pass a directory as the first arg.
```

### MCP (optional)

A local stdio server so any MCP client (Claude Code, Claude desktop, …) can call `cut_review`:

```json
// .mcp.json
{ "mcpServers": { "mf-sync": {
  "command": "uv",
  "args": ["run", "--python", "3.13", "--with", "mcp==1.28.0", "mcp/mf_sync_mcp.py"]
} } }
```

## Privacy

No network, no account, no backend. Health data flows phone → your iCloud → your Mac, and the reconstruction runs locally. The MCP server is stdio-only (no port). Personal data and signing identity stay in gitignored files.

## Limitations & disclaimer

- **Not affiliated** with, endorsed by, or connected to **MacroFactor** or **Stronger By Science**. "MacroFactor" is their trademark. This project only reads data *you* exported to Apple Health and reconstructs metrics locally.
- The **expenditure figure is an independent estimate** (CICO energy-balance), **not** MacroFactor's official adaptive number — and its accuracy is **not yet validated** against a MacroFactor export. Treat it as a guide; supply MacroFactor's own number with `--expenditure` when you want a trusted deficit.
- Expenditure/deficit need **complete daily logging** — they self-suppress (show "insufficient") until the window is fully logged.
- iCloud + HealthKit on a real device require a **paid Apple Developer account**.
- The CLI/MCP consumer is **macOS-only**; the producer app is **iOS**.

## License

MIT.
