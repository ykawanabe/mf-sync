#!/bin/bash
# Install MF Sync git hooks: symlink pre-commit so the Tier-3 gate runs locally.
set -e
ROOT="$(cd "$(dirname "$0")/.." && pwd)"; cd "$ROOT"
chmod +x scripts/pre-commit scripts/test.sh scripts/eval.sh scripts/install-hooks.sh
mkdir -p .git/hooks
ln -sf ../../scripts/pre-commit .git/hooks/pre-commit
echo "Installed: .git/hooks/pre-commit -> scripts/pre-commit"
