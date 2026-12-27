#!/usr/bin/env bash
set -euo pipefail

# Bitwarden CLI helper with OS Keychain / Secret Service session caching.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac

KEYCHAIN_SERVICE="dotfiles-bw-session"
KEYCHAIN_ACCOUNT="${USER:-$(id -un)}"
BW_SESSION_TTL="${DOT_BW_SESSION_TTL:-604800}" # 7 days (0 = no auto-expiry)
BW_KEYCHAIN_ENABLED="${DOT_BW_KEYCHAIN:-1}"
ITEMS=("dotfiles/shell-secrets" "dotfiles/ssh-ansible-gempir" "dotfiles/media-server")

require_bw() {
    command -v bw >/dev/null 2>&1 || { echo "Error: 'bw' not installed. Run '$REPO_ROOT/bootstrap.sh'." >&2; exit 1; }
}

bw_field() {
    bw status 2>/dev/null | python3 -c "import json,sys; print(json.load(sys.stdin).get('$1') or '')" 2>/dev/null || true
}

keychain_read() {
    [[ "$BW_KEYCHAIN_ENABLED" == "1" ]] || return 1
    if [[ "$(uname -s)" == "Darwin" ]] && command -v security >/dev/null 2>&1; then
        security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" -w 2>/dev/null
    elif [[ "$(uname -s)" == "Linux" ]] && command -v secret-tool >/dev/null 2>&1; then
        secret-tool lookup service "$KEYCHAIN_SERVICE" account "$KEYCHAIN_ACCOUNT" 2>/dev/null
    else
        return 1
    fi
}

keychain_save() {
    [[ "$BW_KEYCHAIN_ENABLED" == "1" && -n "$1" ]] || return 0
    local payload
    payload="$(date +%s):$1"
    if [[ "$(uname -s)" == "Darwin" ]] && command -v security >/dev/null 2>&1; then
        local hex
        hex="$(printf '%s' "$payload" | python3 -c 'import sys; print(sys.stdin.buffer.read().hex())')"
        printf 'add-generic-password -U -s %s -a %s -X %s\n' "$KEYCHAIN_SERVICE" "$KEYCHAIN_ACCOUNT" "$hex" \
            | security -i >/dev/null 2>&1 || true
    elif [[ "$(uname -s)" == "Linux" ]] && command -v secret-tool >/dev/null 2>&1; then
        printf '%s' "$payload" | secret-tool store --label="Dotfiles Bitwarden Session" \
            service "$KEYCHAIN_SERVICE" account "$KEYCHAIN_ACCOUNT" 2>/dev/null || true
    fi
}

keychain_clear() {
    if [[ "$(uname -s)" == "Darwin" ]] && command -v security >/dev/null 2>&1; then
        security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1 || true
    elif [[ "$(uname -s)" == "Linux" ]] && command -v secret-tool >/dev/null 2>&1; then
        secret-tool clear service "$KEYCHAIN_SERVICE" account "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1 || true
    fi
}

try_cached() {
    [[ -z "${BW_SESSION:-}" ]] || return 0
    local raw stored_at session
    raw="$(keychain_read)" || return 1
    stored_at="${raw%%:*}"; session="${raw#*:}"
    if [[ -z "$session" || "$stored_at" == "$raw" ]]; then
        keychain_clear; return 1
    fi
    if [[ "$BW_SESSION_TTL" != "0" ]] && (( $(date +%s) - stored_at > BW_SESSION_TTL )); then
        keychain_clear; return 1
    fi
    if [[ "$(BW_SESSION="$session" bw_field status)" == "unlocked" ]]; then
        export BW_SESSION="$session"
        return 0
    fi
    keychain_clear; return 1
}

ensure_unlocked() {
    require_bw
    try_cached || true
    local status
    status="$(bw_field status)"
    case "$status" in
        unlocked) return 0 ;;
        unauthenticated)
            [[ -t 0 ]] || { echo "Bitwarden not logged in (non-interactive)." >&2; exit 1; }
            echo "==> Logging into Bitwarden..." >&2
            BW_SESSION="$(bw login --raw | tr -d '\r\n')"
            ;;
        locked)
            [[ -t 0 ]] || { echo "Bitwarden locked (non-interactive)." >&2; exit 1; }
            echo "==> Unlocking Bitwarden vault..." >&2
            BW_SESSION="$(bw unlock --raw | tr -d '\r\n')"
            ;;
        *) echo "Unexpected Bitwarden status: '${status:-unknown}'" >&2; exit 1 ;;
    esac
    [[ -n "${BW_SESSION:-}" ]] || { echo "Failed to obtain Bitwarden session." >&2; exit 1; }
    export BW_SESSION
    keychain_save "$BW_SESSION"
}

ensure_items() {
    bw sync >/dev/null
    for item in "${ITEMS[@]}"; do
        bw get item "$item" >/dev/null 2>&1 && continue
        local payload
        payload="$(python3 -c 'import base64,json,sys; print(base64.b64encode(json.dumps({"type":2,"name":sys.argv[1],"notes":"","secureNote":{"type":0},"fields":[]}).encode()).decode())' "$item")"
        bw create item "$payload" >/dev/null
        echo "[created] Bitwarden Secure Note: $item" >&2
    done
}

case "${1:-}" in
    try-cached)
        require_bw
        try_cached && printf 'export BW_SESSION=%q\n' "$BW_SESSION"
        ;;
    ensure-ready)
        ensure_unlocked
        ensure_items
        printf 'export BW_SESSION=%q\n' "$BW_SESSION"
        ;;
    status)
        require_bw
        cached="no"; try_cached && cached="yes"
        status="$(bw_field status)"
        echo "Bitwarden : ${status:-unknown} ($(bw_field userEmail))"
        echo "Keychain  : ${cached} (TTL: ${BW_SESSION_TTL}s)"
        if [[ "$status" == "unlocked" ]]; then
            for item in "${ITEMS[@]}"; do
                bw get item "$item" >/dev/null 2>&1 && echo "  [ok]      $item" || echo "  [missing] $item"
            done
        fi
        ;;
    lock)
        require_bw
        keychain_clear
        bw lock >/dev/null 2>&1 || true
        echo "Bitwarden locked and keychain cache cleared."
        ;;
    *)
        echo "Usage: bw-helper.sh <status | lock | ensure-ready | try-cached>" >&2
        exit 2
        ;;
esac
