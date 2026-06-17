#!/bin/bash
# Tier 2 — reconstruction accuracy eval.
#
# Body-weight trend reconstruction (and its MacroFactor golden) was removed: the
# app now just surfaces MacroFactor's own logged nutrition out of Apple Health —
# a passthrough of HealthKit's per-day sums, with nothing reconstructed to score.
# Weight comes from a dedicated scale source (e.g. Withings), not from here.
#
# Kept as a no-op so the pre-commit gate / CI step stays valid; correctness now
# lives entirely in the engine unit tests (swift test).
echo "==> eval: no accuracy golden — intake is a passthrough of Apple Health sums (nothing to score)."
exit 0
