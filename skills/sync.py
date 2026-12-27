#!/usr/bin/env python3
"""Declarative global agent skills manager backed by `npx skills`."""

from __future__ import annotations

import json
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

MANIFEST_PATH = Path(__file__).resolve().parent / "manifest.json"


def require_npx() -> str:
    npx = shutil.which("npx")
    if not npx:
        print("Error: 'npx' (Node.js) is required to manage agent skills.", file=sys.stderr)
        raise SystemExit(1)
    return npx


def load_manifest() -> dict[str, Any]:
    return json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))


def list_installed() -> dict[str, dict[str, Any]]:
    proc = subprocess.run(
        [require_npx(), "--yes", "skills", "ls", "-g", "--json"],
        capture_output=True, text=True, check=False,
    )
    if proc.returncode != 0:
        print(proc.stderr or proc.stdout, file=sys.stderr)
        raise SystemExit(proc.returncode)
    items = json.loads(proc.stdout) if proc.stdout.strip() else []
    return {s["name"]: s for s in items}


def cmd_status() -> int:
    m = load_manifest()
    agents = set(m.get("agents", []))
    desired = {s["name"]: s for s in m.get("skills", [])}
    installed = list_installed()

    for name in sorted(desired):
        spec = desired[name]
        live = installed.get(name)
        if not live:
            print(f"  [missing]   {name}  ({spec['source']})")
            continue
        missing_agents = sorted(agents - set(live.get("agentIds") or []))
        if missing_agents:
            print(f"  [drift]     {name}  (missing: {', '.join(missing_agents)})")
        else:
            print(f"  [ok]        {name}  ({spec['source']})")

    for name in sorted(set(installed) - set(desired)):
        src = installed[name].get("source")
        tag = f"source: {src} — run 'dot capture'" if src else "untracked"
        print(f"  [extra]     {name}  ({tag})")
    return 0


def cmd_capture() -> int:
    m = load_manifest()
    by_name = {s["name"]: s for s in m.get("skills", [])}
    added: list[str] = []

    for name, live in list_installed().items():
        src = live.get("source")
        if src and by_name.get(name, {}).get("source") != src:
            by_name[name] = {"name": name, "source": src}
            added.append(f"{name} ({src})")

    m["agents"] = sorted(set(m.get("agents", [])))
    m["skills"] = sorted(by_name.values(), key=lambda s: s["name"])
    MANIFEST_PATH.write_text(json.dumps(m, indent=2) + "\n", encoding="utf-8")

    if added:
        print("Captured skills into skills/manifest.json:", ", ".join(added))
    else:
        print("No new tracked skills to capture.")
    return 0


def cmd_sync(dry_run: bool, prune: bool) -> int:
    npx = require_npx()
    m = load_manifest()
    agents: list[str] = m.get("agents", [])
    desired = {s["name"]: s for s in m.get("skills", [])}
    installed = list_installed()

    todo = [
        spec for name, spec in sorted(desired.items())
        if name not in installed
        or (set(agents) - set(installed[name].get("agentIds") or []))
    ]

    if not todo:
        print("All declared skills are already in sync.")
    else:
        for spec in todo:
            cmd = [npx, "--yes", "skills", "add", spec["source"], "--skill", spec["name"], "-g", "-y", "--no-telemetry"]
            if agents:
                cmd.extend(["-a", *agents])
            if dry_run:
                print("[dry-run]", " ".join(cmd))
            else:
                subprocess.run(cmd, check=True)

    if prune:
        for name in sorted(set(installed) - set(desired)):
            if not installed[name].get("source"):
                continue
            cmd = [npx, "--yes", "skills", "remove", name, "-g", "-y"]
            if dry_run:
                print("[dry-run]", " ".join(cmd))
            else:
                subprocess.run(cmd, check=True)
    return 0


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "status"
    flags = set(argv[2:])
    if cmd == "status":
        return cmd_status()
    if cmd == "capture":
        return cmd_capture()
    if cmd == "sync":
        return cmd_sync(dry_run="--dry-run" in flags, prune="--prune" in flags)
    if cmd == "update":
        return subprocess.run([require_npx(), "--yes", "skills", "update", "-g", "-y"], check=False).returncode
    print("Usage: sync.py <status | sync [--dry-run] [--prune] | capture | update>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
