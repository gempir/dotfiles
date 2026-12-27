#!/usr/bin/env python3
"""Allowlist-based Chatterino settings adapter (macOS & Linux)."""

from __future__ import annotations

import copy
import json
import platform
import shutil
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
ALLOWLIST_PATH = HERE / "allowed-keys.json"
SHARED_SETTINGS = HERE / "settings.shared.json"
SHARED_COMMANDS = HERE / "commands.json"
_MISSING = object()


def allowed_keys() -> list[str]:
    return json.loads(ALLOWLIST_PATH.read_text(encoding="utf-8"))["allowedKeys"]


def get_path(obj: dict[str, Any], dotted: str) -> Any:
    cur: Any = obj
    for part in dotted.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return _MISSING
        cur = cur[part]
    return cur


def set_path(obj: dict[str, Any], dotted: str, value: Any) -> None:
    parts = dotted.split(".")
    cur = obj
    for part in parts[:-1]:
        nxt = cur.get(part)
        if not isinstance(nxt, dict):
            nxt = {}
            cur[part] = nxt
        cur = nxt
    cur[parts[-1]] = copy.deepcopy(value)


def dump_json(data: dict[str, Any]) -> str:
    return json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def live_dir() -> Path:
    if platform.system() == "Darwin":
        return Path.home() / "Library" / "Application Support" / "chatterino" / "Settings"
    if platform.system() == "Linux":
        return Path.home() / ".local" / "share" / "chatterino" / "Settings"
    raise RuntimeError(f"Unsupported OS: {platform.system()}")


def cmd_apply() -> int:
    raw = sys.stdin.read()
    merged: dict[str, Any] = json.loads(raw) if raw.strip() else {}
    shared: dict[str, Any] = json.loads(SHARED_SETTINGS.read_text(encoding="utf-8"))
    for key in allowed_keys():
        val = get_path(shared, key)
        if val is not _MISSING:
            set_path(merged, key, val)
    sys.stdout.write(dump_json(merged))
    return 0


def cmd_extract(src: Path, dst: Path) -> int:
    source = json.loads(src.read_text(encoding="utf-8"))
    out: dict[str, Any] = {}
    for key in allowed_keys():
        val = get_path(source, key)
        if val is not _MISSING:
            set_path(out, key, val)
    dst.write_text(dump_json(out), encoding="utf-8")
    return 0


def cmd_capture(target_dir: Path | None) -> int:
    d = target_dir or live_dir()
    settings = d / "settings.json"
    if not settings.exists():
        print(f"Chatterino settings.json not found at {settings}", file=sys.stderr)
        return 1
    cmd_extract(settings, SHARED_SETTINGS)
    print(f"Captured approved Chatterino settings -> {SHARED_SETTINGS}")
    commands = d / "commands.json"
    if commands.exists() and commands.resolve() != SHARED_COMMANDS.resolve():
        shutil.copyfile(commands, SHARED_COMMANDS)
        print(f"Captured Chatterino commands -> {SHARED_COMMANDS}")
    return 0


def main(argv: list[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else ""
    if cmd == "apply":
        return cmd_apply()
    if cmd == "capture":
        return cmd_capture(Path(argv[2]).expanduser() if len(argv) > 2 else None)
    if cmd == "extract" and len(argv) == 4:
        return cmd_extract(Path(argv[2]), Path(argv[3]))
    print("Usage: sync.py <apply | capture [dir] | extract <src> <dst>>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
