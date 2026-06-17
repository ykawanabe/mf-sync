# MF Sync

MacroFactor has no API to get your food log back out. MF Sync pulls it from the nutrition data MacroFactor writes into Apple Health and shows it as a per-day list — calories and protein/carb/fat, one row per day. No API, no extra apps. You get it in three places: on the phone, on the command line, and as an MCP tool an AI agent can call.

Body weight is **not** here on purpose — read it from a dedicated scale source (e.g. the Withings app/API). MF Sync's job is the *food* data, which has no other way out.

## Why

MacroFactor has no public API, and in May 2026 it turned on Firebase App Check, so every third-party client now gets a `401`. That leaves HealthKit as the only durable way to get your food log out, except macOS has no HealthKit. So the producer is a small native iOS app. It reads Health on the phone and writes one tiny JSON file per day to iCloud; a Mac (or an agent) reads those back.

```
iPhone:  MacroFactor → Apple Health → [MFSync app] → iCloud (one JSON/day)
Mac:     iCloud files → MFSyncKit (engine) → intake review  (CLI · MCP · agent)
```

What Apple Health carries from MacroFactor: calories, protein/carb/fat. MacroFactor's *adaptive targets* aren't synced, so the protein floor is a manual input.

## Components

- **`MFSyncKit`** — pure SwiftPM engine (no HealthKit/UIKit): the day-file data contract + recent calorie/PFC averages and protein-floor status. Fully unit-tested.
- **`MFSync`** — thin SwiftUI iOS app (xcodegen): reads Health → writes per-day JSON to its iCloud container, background-delivery refresh, a per-day food list restored on launch.
- **`mfsync`** — CLI: reads the day-files → prints the intake review (`--json` for agents).
- **`mcp/mf_sync_mcp.py`** — a local stdio MCP server exposing `intake_review` + `recent_day_files` as typed tools.

## Design

**Food-only.** MF Sync surfaces MacroFactor's logged nutrition out of Apple Health and nothing more — a faithful passthrough, no reconstruction. The intake review adds your recent calorie/PFC averages and protein-floor status. Weight comes from elsewhere.

## Requirements

- macOS with Xcode (Swift 6 toolchain), an iOS device for the producer app.
- [`xcodegen`](https://github.com/yonsm/XcodeGen) (`brew install xcodegen`).
- A MacroFactor account exporting to Apple Health; a paid Apple Developer account if you want the iCloud container on device.

## Setup

**Just want the steps?** See [QUICKSTART.md](QUICKSTART.md) — follow it top to bottom.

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
swift run mfsync --protein-floor 155     # human-readable intake review
swift run mfsync --json                   # structured (for agents)
# override the data dir with MFSYNC_DIR=/path, or pass a directory as the first arg.
```

### MCP (optional)

A local stdio server so any MCP client (Claude Code, Claude desktop, …) can call `intake_review`:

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

- **Not affiliated** with, endorsed by, or connected to MacroFactor or Stronger By Science. "MacroFactor" is their trademark. This project only reads data *you* exported to Apple Health.
- iCloud and HealthKit on a real device require a paid Apple Developer account.
- The CLI/MCP consumer is macOS-only; the producer app is iOS.

## License

MIT.
