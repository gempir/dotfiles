#!/usr/bin/env python3
"""Allowlist-based Chatterino settings adapter for chezmoi and `dot capture`.

Commands:
  apply               Read live settings.json from stdin, merge approved keys
                      from settings.shared.json on top, write result to stdout.
  capture [path]      Extract approved keys from live settings.json (or path)
                      into settings.shared.json and copy commands.json.
  extract <src> <dst> Extract approved keys from <src> into <dst>.
"""

from __future__ import annotations

import copy
import json
import os
import platform
import shutil
import sys
from pathlib import Path
from typing import Any

HERE = Path(__file__).resolve().parent
ALLOWLIST_PATH = HERE / "allowed-keys.json"
SHARED_SETTINGS_PATH = HERE / "settings.shared.json"
SHARED_COMMANDS_PATH = HERE / "commands.json"

_MISSING = object()


def load_allowed_keys() -> list[str]:
    data = json.loads(ALLOWLIST_PATH.read_text(encoding="utf-8"))
    keys = data.get("allowedKeys", [])
    if not isinstance(keys, list) or not all(isinstance(k, str) for k in keys):
        raise ValueError(f"Invalid allowedKeys in {ALLOWLIST_PATH}")
    return keys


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


def extract_allowed(source: dict[str, Any], allowed_keys: list[str]) -> dict[str, Any]:
    out: dict[str, Any] = {}
    for key in allowed_keys:
        val = get_path(source, key)
        if val is not _MISSING:
            set_path(out, key, val)
    return out


def merge_allowed(
    live: dict[str, Any], shared: dict[str, Any], allowed_keys: list[str]
) -> dict[str, Any]:
    merged = copy.deepcopy(live) if isinstance(live, dict) else {}
    for key in allowed_keys:
        val = get_path(shared, key)
        if val is not _MISSING:
            set_path(merged, key, val)
    return merged


def default_live_dir() -> Path:
    system = platform.system()
    home = Path.home()
    if system == "Darwin":
        return home / "Library" / "Application Support" / "chatterino" / "Settings"
    if system == "Linux":
        return home / ".local" / "share" / "chatterino" / "Settings"
    if system == "Windows":
        appdata = os.environ.get("APPDATA")
        base = Path(appdata) if appdata else home / "AppData" / "Roaming"
        return base / "Chatterino2" / "Settings"
    raise RuntimeError(f"Unsupported OS: {system}")


def format_json(data: dict[str, Any]) -> str:
    return json.dumps(data, indent=2, sort_keys=True, ensure_ascii=False) + "\n"


def cmd_apply() -> int:
    raw = sys.stdin.read()
    live: dict[str, Any] = json.loads(raw) if raw.strip() else {}
    shared: dict[str, Any] = json.loads(SHARED_SETTINGS_PATH.read_text(encoding="utf-8"))
    allowed = load_allowed_keys()
    merged = merge_allowed(live, shared, allowed)
    sys.stdout.write(format_json(merged))
    return 0


def cmd_extract(src: Path, dst: Path) -> int:
    source = json.loads(src.read_text(encoding="utf-8"))
    allowed = load_allowed_keys()
    extracted = extract_allowed(source, allowed)
    dst.write_text(format_json(extracted), encoding="utf-8")
    return 0


def cmd_capture(settings_dir: Path | None) -> int:
    live_dir = settings_dir or default_live_dir()
    live_settings = live_dir / "settings.json"
    live_commands = live_dir / "commands.json"

    if not live_settings.exists():
        print(f"Chatterino settings.json not found at: {live_settings}", file=sys.stderr)
        return 1

    cmd_extract(live_settings, SHARED_SETTINGS_PATH)
    print(f"Captured approved Chatterino settings -> {SHARED_SETTINGS_PATH}")

    if live_commands.exists():
        if live_commands.resolve() != SHARED_COMMANDS_PATH.resolve():
            shutil.copyfile(live_commands, SHARED_COMMANDS_PATH)
            print(f"Captured Chatterino commands -> {SHARED_COMMANDS_PATH}")
    else:
        print(f"Note: commands.json not found at {live_commands}; skipped.")

    return 0


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        print(__doc__.strip(), file=sys.stderr)
        return 2

    cmd = argv[1]
    if cmd == "apply":
        return cmd_apply()
    if cmd == "capture":
        target = Path(argv[2]).expanduser() if len(argv) >= 3 else None
        return cmd_capture(target)
    if cmd == "extract" and len(argv) == 4:
        return cmd_extract(Path(argv[2]), Path(argv[3]))

    print(__doc__.strip(), file=sys.stderr)
    return 2


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
