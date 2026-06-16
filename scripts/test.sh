#!/bin/bash
# MF Sync test runner — three speed tiers (mirrors Iron Flow).
#
#   ./scripts/test.sh unit    engine unit tests only (swift test) — fast, no sim
#   ./scripts/test.sh fast    unit + iOS app build (simulator)        [default]
#   ./scripts/test.sh full    unit + app build + app tests + eval
#
# Extra args after the mode are forwarded to `swift test`, e.g.
#   ./scripts/test.sh unit --filter TrendWeight
set -e

MODE="${1:-fast}"; shift || true
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
DEST='platform=iOS Simulator,name=iPhone 17 Pro'
APP_PROJ="App/MFSync.xcodeproj"
SCHEME="MFSync"

run_engine() { echo "==> Engine unit tests (swift test)"; swift test "$@"; }

ensure_proj() {
    [ -d "$APP_PROJ" ] && return 0
    if [ -f "App/project.yml" ] && command -v xcodegen >/dev/null 2>&1; then
        echo "==> Generating Xcode project (xcodegen)"; ( cd App && xcodegen generate >/dev/null )
    fi
}

build_app() {
    ensure_proj
    [ -d "$APP_PROJ" ] || { echo "==> No app project yet — skipping app build."; return 0; }
    echo "==> Build iOS app (simulator)"
    xcodebuild build -project "$APP_PROJ" -scheme "$SCHEME" -destination "$DEST" -quiet
}

test_app() {
    ensure_proj
    [ -d "$APP_PROJ" ] || { echo "==> No app project yet — skipping app tests."; return 0; }
    echo "==> App unit tests (simulator)"
    xcodebuild test -project "$APP_PROJ" -scheme "$SCHEME" -destination "$DEST" \
        -only-testing:MFSyncTests -parallel-testing-enabled NO -quiet
}

case "$MODE" in
    unit) run_engine "$@" ;;
    fast) run_engine; build_app ;;
    full) run_engine; build_app; test_app; ./scripts/eval.sh ;;
    *) echo "usage: $0 {unit|fast|full} [extra swift test args]" >&2; exit 2 ;;
esac

echo "==> test.sh ($MODE) OK"
