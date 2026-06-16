#!/usr/bin/env python3
"""MF Sync MCP server — exposes the reconstructed cut review (trend weight,
rate, guarded expenditure, deficit, projection, protein floor) as typed tools
for any MCP agent. It's a thin wrapper: the math lives in MFSyncKit and is
reached through the tested `mfsync` CLI (`--json`), so there's no second
implementation to drift.

Run (also how .mcp.json launches it):
    uv run --python 3.13 --with mcp==1.28.0 mcp/mf_sync_mcp.py
"""
import glob
import json
import os
import subprocess

from mcp.server.fastmcp import FastMCP

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN = os.path.join(REPO, ".build", "release", "mfsync")

mcp = FastMCP("mf-sync")


def _mfsync(extra: list[str]) -> dict:
    cmd = ([BIN] if os.path.exists(BIN) else ["swift", "run", "-q", "mfsync"]) + ["--json"] + extra
    try:
        out = subprocess.run(cmd, cwd=REPO, capture_output=True, text=True, timeout=180)
    except Exception as e:  # noqa: BLE001
        return {"error": f"failed to run mfsync: {e}"}
    if out.returncode != 0:
        return {"error": out.stderr.strip() or f"mfsync exited {out.returncode}"}
    text = out.stdout.strip()
    try:
        return json.loads(text)
    except json.JSONDecodeError:
        return {"note": text}  # e.g. the friendly "no day-files yet" message


# recent_day_files returns raw file contents to the MCP client, so reads are
# confined to the iCloud Mobile Documents tree — a poisoned MFSYNC_DIR can't
# point the tool at an arbitrary directory to exfiltrate other *.json files.
_ALLOWED_ROOT = os.path.realpath(os.path.expanduser("~/Library/Mobile Documents"))


def _confined(path: str) -> bool:
    try:
        resolved = os.path.realpath(path)
    except OSError:
        return False
    return resolved == _ALLOWED_ROOT or resolved.startswith(_ALLOWED_ROOT + os.sep)


def _data_dir() -> str | None:
    mobile = os.path.expanduser("~/Library/Mobile Documents")
    candidates: list[str] = []
    env = os.environ.get("MFSYNC_DIR")
    if env and _confined(env):  # honor MFSYNC_DIR only if it stays under iCloud Mobile Documents
        candidates.append(env)
    candidates += sorted(glob.glob(os.path.join(mobile, "iCloud~*~MFSync/Documents/MF-Sync")))
    candidates.append(os.path.join(mobile, "com~apple~CloudDocs/MF-Sync"))
    return next(
        (c for c in candidates if _confined(c) and os.path.isdir(c) and glob.glob(os.path.join(c, "*.json"))),
        None,
    )


@mcp.tool()
def cut_review(
    target_kg: float | None = None,
    protein_floor_g: float | None = None,
    manual_expenditure_kcal: float | None = None,
) -> dict:
    """Current MacroFactor cut review, reconstructed from the synced Apple Health
    day-files: trend weight, rate (kg/wk & %/wk), guarded expenditure + deficit,
    projection to target, and protein-floor status. Expenditure self-suppresses
    when intake data is too incomplete to trust. Pass manual_expenditure_kcal to
    use MacroFactor's own expenditure number for the deficit."""
    args: list[str] = []
    if target_kg is not None:
        args += ["--target", str(target_kg)]
    if protein_floor_g is not None:
        args += ["--protein-floor", str(protein_floor_g)]
    if manual_expenditure_kcal is not None:
        args += ["--expenditure", str(manual_expenditure_kcal)]
    return _mfsync(args)


@mcp.tool()
def recent_day_files(limit: int = 14) -> list:
    """The raw recent day-files (weight + nutrition per day) the review is built
    from — for inspecting the underlying data or doing custom analysis."""
    base = _data_dir()
    if not base:
        return []
    out = []
    for path in sorted(glob.glob(os.path.join(base, "*.json")))[-limit:]:
        try:
            with open(path) as f:
                out.append(json.load(f))
        except (OSError, json.JSONDecodeError):
            pass
    return out


if __name__ == "__main__":
    mcp.run()
