#!/bin/bash
# Tier 2 — reconstruction accuracy vs the MacroFactor golden (docs/DEV_LOOP.md).
#
# The golden (a MacroFactor Quick Export, personal data) lives gitignored under
# Evals/fixtures/. Until M3a's EvalRunner lands, this runs the trend baseline
# golden — it scores the EWMA trend against the captured Withings series and
# auto-skips when the fixture is absent (CI / a fresh clone), exiting 0 so the
# pre-commit gate doesn't block when no golden exists yet.
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
FIXTURE="Evals/fixtures/withings-weight.local.json"

if [ ! -f "$FIXTURE" ]; then
    echo "==> eval: no golden fixture ($FIXTURE) — skipping."
    echo "    Drop a MacroFactor Quick Export (Settings → Data and Privacy → Quick Export) to enable M3a."
    exit 0
fi

echo "==> eval: trend baseline vs golden"
swift test --filter Baseline

echo "==> eval OK"
echo "    Note: expenditure accuracy vs MF (MAE ≤100 kcal) = M3b — pending the Quick Export CSV + ~2wk forward daily data."
