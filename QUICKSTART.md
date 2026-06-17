# Quickstart

Set it up once and forget it — after the one-time setup, HealthKit background delivery keeps your data syncing on its own.

The flow: your **iPhone** writes MacroFactor's Health data to iCloud; your **Mac** reads it back through an MCP tool (or the CLI).

```
iPhone:  MacroFactor → Apple Health → [MFSync app] → iCloud
Mac:     iCloud → MCP tool → your AI agent
```

## You'll need

- A Mac with Xcode (Swift 6) and an iPhone
- `brew install xcodegen uv`
- MacroFactor → Integrations → **Apple Health: ON**
- A paid Apple Developer account (for the on-device app + iCloud)

---

## Automated setup

Run the script and answer the prompts — it writes `App/Signing.xcconfig`, generates the Xcode project, wires up the MCP server, and opens Xcode:

```bash
./scripts/setup.sh
```

Then finish the GUI steps in Xcode (these can't be scripted):

1. Add the **iCloud** and **HealthKit (Background Delivery)** capabilities.
2. Run the app on your iPhone.
3. On the phone: tap **Enable Sync**, grant Health access.

Skip to [Read your data](#read-your-data).

---

## Manual setup

The same steps by hand.

**1 · Signing**

```bash
cp App/Signing.xcconfig.example App/Signing.xcconfig   # set DEVELOPMENT_TEAM + a unique bundle id
```

**2 · Generate + open the project**

```bash
( cd App && xcodegen generate )
open App/MFSync.xcodeproj
```

**3 · In Xcode, on your iPhone**

- Add the **iCloud** and **HealthKit (Background Delivery)** capabilities.
- Run on your iPhone.
- On the phone: tap **Enable Sync**, grant Health access.

**4 · MCP server (optional)**

```json
// .mcp.json
{ "mcpServers": { "mf-sync": {
  "command": "uv",
  "args": ["run", "--python", "3.13", "--with", "mcp==1.28.0", "mcp/mf_sync_mcp.py"]
} } }
```

---

## Read your data

Ask any MCP client (Claude Code, Claude desktop, …) for `cut_review`, or use the terminal:

```bash
swift run mfsync --target 64 --protein-floor 155   # human-readable
swift run mfsync --json                            # structured
```

See [README](README.md) for design, privacy, and limitations.
