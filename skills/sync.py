#!/usr/bin/env python3
"""Declarative global agent skills manager backed by `npx skills`.

Commands:
  status                    Compare skills/manifest.json with installed global skills
  capture                   Record newly installed tracked skills into manifest.json
  sync [--dry-run] [--prune] Install missing skills & align configured agent links
  check                     Check upstream updates via `npx skills check -g`
  update                    Update installed global skills via `npx skills update -g -y`
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
MANIFEST_PATH = HERE / "manifest.json"
LOCAL_SKILLS_DIR = HERE / "local"


def require_npx() -> str:
    npx = shutil.which("npx")
    if not npx:
        print("Error: 'npx' is required to manage agent skills (install Node.js).", file=sys.stderr)
        raise SystemExit(1)
    return npx


def load_manifest() -> dict[str, Any]:
    data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    if not isinstance(data.get("skills"), list):
        raise ValueError(f"Invalid manifest: {MANIFEST_PATH}")
    return data


def save_manifest(data: dict[str, Any]) -> None:
    data["agents"] = sorted(set(data.get("agents", [])))
    data["skills"] = sorted(data.get("skills", []), key=lambda s: s["name"])
    MANIFEST_PATH.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def list_installed_skills() -> list[dict[str, Any]]:
    npx = require_npx()
    proc = subprocess.run(
        [npx, "--yes", "skills", "ls", "-g", "--json"],
        capture_output=True,
        text=True,
        check=False,
    )
    if proc.returncode != 0:
        print(proc.stderr or proc.stdout, file=sys.stderr)
        raise SystemExit(proc.returncode)

    stdout = proc.stdout.strip()
    if not stdout:
        return []
    return json.loads(stdout)


def list_local_skills() -> list[Path]:
    if not LOCAL_SKILLS_DIR.is_dir():
        return []
    return sorted(
        p for p in LOCAL_SKILLS_DIR.iterdir()
        if p.is_dir() and (p / "SKILL.md").is_file()
    )


def cmd_status() -> int:
    manifest = load_manifest()
    desired_agents = set(manifest.get("agents", []))
    desired_skills = {s["name"]: s for s in manifest.get("skills", [])}
    local_skills = {p.name: p for p in list_local_skills()}
    installed = {s["name"]: s for s in list_installed_skills()}

    print(f"Manifest: {MANIFEST_PATH}")
    print(f"Configured agents ({len(desired_agents)}): {', '.join(sorted(desired_agents))}")
    print("")

    print("Declared skills:")
    for name in sorted(desired_skills):
        spec = desired_skills[name]
        live = installed.get(name)
        if not live:
            print(f"  [missing]   {name}  ({spec['source']})")
            continue

        live_agents = set(live.get("agentIds") or [])
        missing_agents = sorted(desired_agents - live_agents)
        live_source = live.get("source")

        issues: list[str] = []
        if live_source and live_source != spec["source"]:
            issues.append(f"source={live_source}, manifest={spec['source']}")
        if missing_agents:
            issues.append(f"missing agents: {', '.join(missing_agents)}")

        if issues:
            print(f"  [drift]     {name}  ({'; '.join(issues)})")
        else:
            print(f"  [ok]        {name}  ({spec['source']})")

    if local_skills:
        print("")
        print("Dotfiles-local skills (skills/local/):")
        agents_dir = Path.home() / ".agents" / "skills"
        for name, src in sorted(local_skills.items()):
            target = agents_dir / name
            if target.is_symlink() and target.resolve() == src.resolve():
                print(f"  [ok]        {name}")
            else:
                print(f"  [unlinked]  {name}  (run 'dot skills sync')")

    extras = sorted(set(installed) - set(desired_skills) - set(local_skills))
    if extras:
        print("")
        print("Installed locally but not in manifest:")
        for name in extras:
            live = installed[name]
            src = live.get("source")
            if src:
                print(f"  [extra]     {name}  (source: {src} — run 'dot skills capture' to track)")
            else:
                print(f"  [untracked] {name}  (no upstream source; add to gempir/skills or skills/local/)")

    return 0


def cmd_capture() -> int:
    manifest = load_manifest()
    by_name = {s["name"]: s for s in manifest.get("skills", [])}
    local_names = {p.name for p in list_local_skills()}
    installed = list_installed_skills()

    added: list[str] = []
    untracked: list[str] = []

    for live in installed:
        name = live["name"]
        if name in local_names:
            continue
        src = live.get("source")
        if not src:
            untracked.append(name)
            continue
        if name not in by_name:
            by_name[name] = {"name": name, "source": src}
            added.append(f"{name} ({src})")
        elif by_name[name].get("source") != src:
            by_name[name]["source"] = src
            added.append(f"{name} (updated source -> {src})")

    manifest["skills"] = list(by_name.values())
    save_manifest(manifest)

    if added:
        print("Updated skills/manifest.json:")
        for entry in added:
            print(f"  + {entry}")
    else:
        print("No new tracked skills to capture.")

    if untracked:
        print("")
        print("Skipped local skills with no upstream source:")
        for name in sorted(untracked):
            print(f"  - {name}  (publish to gempir/skills or move to skills/local/{name}/)")

    return 0


def link_local_skills(dry_run: bool) -> None:
    local_skills = list_local_skills()
    if not local_skills:
        return

    canonical_root = Path.home() / ".agents" / "skills"
    claude_root = Path.home() / ".claude" / "skills"

    for src in local_skills:
        target = canonical_root / src.name
        if not (target.is_symlink() and target.resolve() == src.resolve()):
            if dry_run:
                print(f"[dry-run] ln -s {src} {target}")
            else:
                canonical_root.mkdir(parents=True, exist_ok=True)
                if target.is_symlink() or target.exists():
                    if target.is_dir() and not target.is_symlink():
                        print(
                            f"Warning: {target} is a real directory; skipping symlink for local skill '{src.name}'.",
                            file=sys.stderr,
                        )
                        continue
                    target.unlink()
                target.symlink_to(src)
                print(f"Linked local skill: {src.name} -> {target}")

        if claude_root.parent.is_dir():
            claude_target = claude_root / src.name
            rel = Path("../..") / ".agents" / "skills" / src.name
            if not claude_target.exists() and not claude_target.is_symlink():
                if dry_run:
                    print(f"[dry-run] ln -s {rel} {claude_target}")
                else:
                    claude_root.mkdir(parents=True, exist_ok=True)
                    claude_target.symlink_to(rel)


def cmd_sync(dry_run: bool, prune: bool) -> int:
    npx = require_npx()
    manifest = load_manifest()
    agents: list[str] = manifest.get("agents", [])
    desired_skills = {s["name"]: s for s in manifest.get("skills", [])}
    local_names = {p.name for p in list_local_skills()}
    installed = {s["name"]: s for s in list_installed_skills()}

    desired_agents = set(agents)
    to_install: list[dict[str, Any]] = []

    for name in sorted(desired_skills):
        spec = desired_skills[name]
        live = installed.get(name)
        if not live:
            to_install.append(spec)
            continue
        live_agents = set(live.get("agentIds") or [])
        if desired_agents - live_agents or (live.get("source") and live["source"] != spec["source"]):
            to_install.append(spec)

    if not to_install:
        print("All declared manifest skills are already installed and linked.")
    else:
        for spec in to_install:
            cmd = [
                npx, "--yes", "skills", "add", spec["source"],
                "--skill", spec["name"],
                "-g", "-y", "--no-telemetry",
            ]
            if agents:
                cmd.extend(["-a", *agents])

            if dry_run:
                print("[dry-run]", " ".join(cmd))
            else:
                print(f"Syncing {spec['name']} from {spec['source']}...")
                subprocess.run(cmd, check=True)

    link_local_skills(dry_run=dry_run)

    if prune:
        extras = sorted(set(installed) - set(desired_skills) - local_names)
        for name in extras:
            live = installed[name]
            if not live.get("source"):
                print(f"Skipping untracked local skill during prune: {name}")
                continue
            cmd = [npx, "--yes", "skills", "remove", name, "-g", "-y"]
            if dry_run:
                print("[dry-run]", " ".join(cmd))
            else:
                print(f"Pruning {name}...")
                subprocess.run(cmd, check=True)

    return 0


def cmd_passthrough(subcmd: list[str]) -> int:
    npx = require_npx()
    return subprocess.run([npx, "--yes", "skills", *subcmd], check=False).returncode


def main(argv: list[str]) -> int:
    if len(argv) < 2 or argv[1] in ("-h", "--help"):
        print(__doc__.strip())
        return 0

    cmd = argv[1]
    flags = set(argv[2:])

    if cmd == "status":
        return cmd_status()
    if cmd == "capture":
        return cmd_capture()
    if cmd == "sync":
        return cmd_sync(dry_run="--dry-run" in flags, prune="--prune" in flags)
    if cmd == "check":
        return cmd_passthrough(["check", "-g"])
    if cmd == "update":
        return cmd_passthrough(["update", "-g", "-y"])

    print(f"Unknown skills command: {cmd}", file=sys.stderr)
    print(__doc__.strip(), file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
