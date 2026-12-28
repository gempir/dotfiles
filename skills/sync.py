#!/usr/bin/env python3
"""Declarative global agent skills manager backed by `npx skills`."""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

MANIFEST_PATH = Path(__file__).resolve().parent / "manifest.json"

USE_COLOR = sys.stdout.isatty() and not os.environ.get("NO_COLOR")
GREEN = "\033[32m" if USE_COLOR else ""
YELLOW = "\033[33m" if USE_COLOR else ""
RED = "\033[31m" if USE_COLOR else ""
MAGENTA = "\033[35m" if USE_COLOR else ""
RESET = "\033[0m" if USE_COLOR else ""


def badge(label: str, color: str) -> str:
    return f"{color}[{label:<7}]{RESET}"


def require_npx() -> str:
    npx = shutil.which("npx")
    if not npx:
        print(f"{RED}Error:{RESET} 'npx' (Node.js) is required to manage agent skills.", file=sys.stderr)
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
        print(f"{RED}{proc.stderr or proc.stdout}{RESET}", file=sys.stderr)
        raise SystemExit(proc.returncode)
    items = json.loads(proc.stdout) if proc.stdout.strip() else []
    return {s["name"]: s for s in items}


def print_status(synced_names: set[str] | None = None) -> int:
    synced_names = synced_names or set()
    m = load_manifest()
    agents = set(m.get("agents", []))
    desired = {s["name"]: s for s in m.get("skills", [])}
    installed = list_installed()

    for name in sorted(desired):
        spec = desired[name]
        live = installed.get(name)
        if not live:
            print(f"  {badge('missing', RED)} {name}  ({spec['source']})")
            continue
        missing_agents = sorted(agents - set(live.get("agentIds") or []))
        if missing_agents:
            print(f"  {badge('drift', YELLOW)} {name}  (missing: {', '.join(missing_agents)})")
        elif name in synced_names:
            print(f"  {badge('synced', YELLOW)} {name}  ({spec['source']})")
        else:
            print(f"  {badge('ok', GREEN)} {name}  ({spec['source']})")

    for name in sorted(set(installed) - set(desired)):
        src = installed[name].get("source")
        tag = f"source: {src} — run 'dotf capture'" if src else "untracked"
        print(f"  {badge('extra', MAGENTA)} {name}  ({tag})")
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
        print(f"{YELLOW}Captured skills into skills/manifest.json:{RESET}", ", ".join(added))
    else:
        print(f"{GREEN}No new tracked skills to capture.{RESET}")
    return 0


def cmd_sync(dry_run: bool, prune: bool, quiet_summary: bool = False) -> int:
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

    synced: set[str] = set()
    for spec in todo:
        cmd = [npx, "--yes", "skills", "add", spec["source"], "--skill", spec["name"], "-g", "-y", "--no-telemetry"]
        if agents:
            cmd.extend(["-a", *agents])
        if dry_run:
            print("[dry-run]", " ".join(cmd))
        else:
            subprocess.run(cmd, check=True)
            synced.add(spec["name"])

    if prune:
        for name in sorted(set(installed) - set(desired)):
            if not installed[name].get("source"):
                continue
            cmd = [npx, "--yes", "skills", "remove", name, "-g", "-y"]
            if dry_run:
                print("[dry-run]", " ".join(cmd))
            else:
                subprocess.run(cmd, check=True)

    if not dry_run:
        if quiet_summary:
            print_status(synced_names=synced)
        elif not todo:
            print(f"{GREEN}All declared skills are already in sync.{RESET}")
        else:
            print_status(synced_names=synced)
    return 0


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "status"
    flags = set(argv[2:])
    if cmd == "status":
        return print_status()
    if cmd == "capture":
        return cmd_capture()
    if cmd == "sync":
        return cmd_sync(
            dry_run="--dry-run" in flags,
            prune="--prune" in flags,
            quiet_summary="--status" in flags,
        )
    if cmd == "update":
        return subprocess.run([require_npx(), "--yes", "skills", "update", "-g", "-y"], check=False).returncode
    print("Usage: sync.py <status | sync [--dry-run] [--prune] | capture | update>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
