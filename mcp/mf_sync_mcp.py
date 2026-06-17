#!/usr/bin/env python3
"""MF Sync MCP server — exposes the recent intake review (protein-floor status
and the calorie/PFC averages) as typed tools for any MCP agent. It's a thin
wrapper: the math lives in MFSyncKit and is reached through the tested `mfsync`
CLI (`--json`), so there's no second implementation to drift. (Body weight is
not tracked here — read it from a dedicated scale source, e.g. Withings.)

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
def intake_review(protein_floor_g: float | None = None) -> dict:
    """Current MacroFactor intake review, from the synced Apple Health day-files:
    protein-floor status and the recent calorie/PFC averages over fully-logged
    days. (No body weight — read that from a dedicated scale source, e.g.
    Withings.)"""
    args: list[str] = []
    if protein_floor_g is not None:
        args += ["--protein-floor", str(protein_floor_g)]
    return _mfsync(args)


@mcp.tool()
def recent_day_files(limit: int = 14) -> list:
    """The raw recent day-files (nutrition per day) the review is built from — for
    inspecting the underlying data or doing custom analysis."""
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
