#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

KEYCHAIN_SERVICE="dotfiles-bw-session"
KEYCHAIN_ACCOUNT="${USER:-$(id -un)}"
# Default cache lifetime: 7 days (in seconds). Set DOT_BW_SESSION_TTL=0 for no
# automatic expiry, or DOT_BW_KEYCHAIN=0 to disable OS keyring caching.
BW_SESSION_TTL="${DOT_BW_SESSION_TTL:-604800}"
BW_KEYCHAIN_ENABLED="${DOT_BW_KEYCHAIN:-1}"

ITEMS=(
    "dotfiles/shell-secrets"
    "dotfiles/ssh-ansible-gempir"
    "dotfiles/media-server"
)

SECRET_TARGETS=(
    "$HOME/.ssh/id_ed25519_ansible_gempir"
    "$HOME/.config/zsh/secrets.zsh"
)

require_cmd() {
    if ! command -v "$1" >/dev/null 2>&1; then
        echo "Error: '$1' is not installed. Run '$REPO_ROOT/bootstrap.sh' first." >&2
        exit 1
    fi
}

bw_status_field() {
    local field="$1"
    bw status 2>/dev/null | python3 -c "import json,sys; print(json.load(sys.stdin).get('$field') or '')" 2>/dev/null || true
}

bw_item_exists() {
    local name="$1"
    bw get item "$name" >/dev/null 2>&1
}

# ------------------------------------------------------------------------------
# OS Keychain / Secret Service caching for BW_SESSION
# ------------------------------------------------------------------------------
keychain_read_raw() {
    [[ "$BW_KEYCHAIN_ENABLED" == "1" ]] || return 1
    case "$(uname -s)" in
        Darwin)
            command -v security >/dev/null 2>&1 || return 1
            security find-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" -w 2>/dev/null || return 1
            ;;
        Linux)
            command -v secret-tool >/dev/null 2>&1 || return 1
            secret-tool lookup service "$KEYCHAIN_SERVICE" account "$KEYCHAIN_ACCOUNT" 2>/dev/null || return 1
            ;;
        *)
            return 1
            ;;
    esac
}

keychain_save() {
    [[ "$BW_KEYCHAIN_ENABLED" == "1" ]] || return 0
    local session="$1"
    [[ -n "$session" ]] || return 0

    local payload
    payload="$(date +%s):${session}"

    case "$(uname -s)" in
        Darwin)
            command -v security >/dev/null 2>&1 || return 0
            local hex
            hex="$(printf '%s' "$payload" | python3 -c 'import sys; print(sys.stdin.buffer.read().hex())')"
            printf 'add-generic-password -U -s %s -a %s -X %s\n' "$KEYCHAIN_SERVICE" "$KEYCHAIN_ACCOUNT" "$hex" \
                | security -i >/dev/null 2>&1 || true
            ;;
        Linux)
            command -v secret-tool >/dev/null 2>&1 || return 0
            printf '%s' "$payload" | secret-tool store --label="Dotfiles Bitwarden Session" \
                service "$KEYCHAIN_SERVICE" account "$KEYCHAIN_ACCOUNT" 2>/dev/null || true
            ;;
    esac
}

keychain_clear() {
    case "$(uname -s)" in
        Darwin)
            command -v security >/dev/null 2>&1 || return 0
            security delete-generic-password -s "$KEYCHAIN_SERVICE" -a "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1 || true
            ;;
        Linux)
            command -v secret-tool >/dev/null 2>&1 || return 0
            secret-tool clear service "$KEYCHAIN_SERVICE" account "$KEYCHAIN_ACCOUNT" >/dev/null 2>&1 || true
            ;;
    esac
}

try_load_cached_session() {
    [[ -z "${BW_SESSION:-}" ]] || return 0

    local raw
    raw="$(keychain_read_raw)" || return 1
    [[ -n "$raw" ]] || return 1

    local stored_at="${raw%%:*}"
    local session="${raw#*:}"
    if [[ -z "$session" || "$stored_at" == "$raw" ]]; then
        keychain_clear
        return 1
    fi

    if [[ "$BW_SESSION_TTL" != "0" ]]; then
        local now age
        now="$(date +%s)"
        age=$((now - stored_at))
        if (( age > BW_SESSION_TTL )); then
            keychain_clear
            return 1
        fi
    fi

    if [[ "$(BW_SESSION="$session" bw_status_field status)" == "unlocked" ]]; then
        BW_SESSION="$session"
        export BW_SESSION
        return 0
    fi

    keychain_clear
    return 1
}

ensure_unlocked() {
    require_cmd bw

    # Reuse a valid session from the OS keychain before prompting
    try_load_cached_session || true

    local status
    status="$(bw_status_field status)"

    case "$status" in
        unauthenticated)
            if [[ ! -t 0 ]]; then
                echo "Bitwarden CLI is not logged in and stdin is non-interactive. Run: bw login" >&2
                exit 1
            fi
            echo "==> Bitwarden is not logged in — starting 'bw login'..." >&2
            BW_SESSION="$(bw login --raw | tr -d '\r\n')"
            [[ -n "$BW_SESSION" ]] || { echo "Bitwarden login did not return a session key." >&2; exit 1; }
            export BW_SESSION
            keychain_save "$BW_SESSION"
            ;;
        locked)
            if [[ -z "${BW_SESSION:-}" ]]; then
                if [[ ! -t 0 ]]; then
                    echo "Bitwarden vault is locked and stdin is non-interactive. Set BW_SESSION or unlock interactively." >&2
                    exit 1
                fi
                echo "==> Unlocking Bitwarden vault..." >&2
                BW_SESSION="$(bw unlock --raw | tr -d '\r\n')"
                [[ -n "$BW_SESSION" ]] || { echo "Bitwarden unlock did not return a session key." >&2; exit 1; }
                export BW_SESSION
                keychain_save "$BW_SESSION"
            fi
            ;;
        unlocked)
            ;;
        *)
            echo "Unable to determine Bitwarden status (got: '${status:-unknown}')." >&2
            exit 1
            ;;
    esac
}

ensure_items_exist() {
    local quiet="${1:-0}"
    bw sync >/dev/null

    for item in "${ITEMS[@]}"; do
        if bw_item_exists "$item"; then
            [[ "$quiet" == "0" ]] && echo "[exists]  $item" >&2
            continue
        fi

        local payload
        payload="$(python3 -c '
import base64, json, sys
name = sys.argv[1]
item = {
    "type": 2,
    "name": name,
    "notes": "",
    "secureNote": {"type": 0},
    "fields": []
}
print(base64.b64encode(json.dumps(item).encode()).decode())
' "$item")"

        bw create item "$payload" >/dev/null
        echo "[created] Bitwarden Secure Note: $item" >&2
    done
}

cmd_try_cached() {
    require_cmd bw
    if try_load_cached_session && [[ -n "${BW_SESSION:-}" ]]; then
        printf 'export BW_SESSION=%q\n' "$BW_SESSION"
        return 0
    fi
    return 1
}

cmd_ensure_ready() {
    ensure_unlocked
    ensure_items_exist 1
    if [[ -n "${BW_SESSION:-}" ]]; then
        printf 'export BW_SESSION=%q\n' "$BW_SESSION"
    fi
}

cmd_status() {
    require_cmd bw
    local cached="no"
    if try_load_cached_session; then
        cached="yes"
    fi

    local status email
    status="$(bw_status_field status)"
    email="$(bw_status_field userEmail)"
    echo "Bitwarden status : ${status:-unknown}"
    echo "Account          : ${email:--}"
    echo "Keychain cache   : ${cached} (TTL: ${BW_SESSION_TTL}s)"

    if [[ "$status" != "unlocked" ]]; then
        echo ""
        echo "Vault is locked. Running 'dot apply' or 'dot diff' will unlock and cache the session."
        return 0
    fi

    echo ""
    echo "Expected dotfiles items:"
    for item in "${ITEMS[@]}"; do
        if bw_item_exists "$item"; then
            echo "  [ok]      $item"
        else
            echo "  [missing] $item"
        fi
    done
}

cmd_unlock() {
    ensure_unlocked
    if [[ -n "${BW_SESSION:-}" ]]; then
        printf 'export BW_SESSION=%q\n' "$BW_SESSION"
    fi
}

cmd_lock() {
    require_cmd bw
    keychain_clear
    bw lock >/dev/null 2>&1 || true
    echo "Bitwarden vault locked and cached keychain session cleared."
}

cmd_bootstrap() {
    ensure_unlocked
    ensure_items_exist 0
    echo ""
    echo "Done. Populate fields/notes in Bitwarden (see secrets/README.md)."
}

cmd_chezmoi_secrets() {
    local action="$1"
    require_cmd chezmoi
    ensure_unlocked
    ensure_items_exist 1

    chezmoi --source "$REPO_ROOT" \
        --override-data '{"secrets":{"bitwarden":true}}' \
        "$action" "${SECRET_TARGETS[@]}"
}

cmd_migrate_vault() {
    ensure_unlocked
    ensure_items_exist 1

    local media_dir="$REPO_ROOT/server/media"
    local vault_ssh="$media_dir/files/ssh/id_ed25519_ansible_gempir.vault"
    local vault_vars="$media_dir/vars/vault.legacy.yml"
    local ansible_vault_bin="ansible-vault"

    if [[ -x "$media_dir/.venv/bin/ansible-vault" ]]; then
        ansible_vault_bin="$media_dir/.venv/bin/ansible-vault"
    elif ! command -v ansible-vault >/dev/null 2>&1; then
        echo "Error: ansible-vault not found. Run 'server/media/run.sh --install-only' or install ansible first." >&2
        exit 1
    fi

    local vault_args=()
    if [[ -f "$media_dir/.vaultpass" ]]; then
        vault_args+=(--vault-password-file "$media_dir/.vaultpass")
    elif [[ -f "$REPO_ROOT/.vaultpass" ]]; then
        vault_args+=(--vault-password-file "$REPO_ROOT/.vaultpass")
    else
        vault_args+=(--ask-vault-pass)
    fi

    if [[ -f "$vault_ssh" ]]; then
        local existing_notes
        existing_notes="$(bw get item "dotfiles/ssh-ansible-gempir" | python3 -c 'import json,sys; print((json.load(sys.stdin).get("notes") or "").strip())')"
        if [[ -n "$existing_notes" ]]; then
            echo "[skip] Bitwarden item 'dotfiles/ssh-ansible-gempir' already has notes populated."
        else
            echo "Decrypting SSH key from $vault_ssh..."
            local key_content item_id updated
            key_content="$("$ansible_vault_bin" view "${vault_args[@]}" "$vault_ssh")"
            item_id="$(bw get item "dotfiles/ssh-ansible-gempir" | python3 -c 'import json,sys; print(json.load(sys.stdin)["id"])')"
            updated="$(bw get item "$item_id" | KEY_CONTENT="$key_content" python3 -c '
import base64, json, os, sys
item = json.load(sys.stdin)
item["notes"] = os.environ["KEY_CONTENT"]
print(base64.b64encode(json.dumps(item).encode()).decode())
')"
            bw edit item "$item_id" "$updated" >/dev/null
            echo "[migrated] dotfiles/ssh-ansible-gempir -> Bitwarden"
        fi
    fi

    if [[ -f "$vault_vars" ]]; then
        echo "Note: '$vault_vars' uses inline !vault strings."
        echo "Add email_user, email_password, cf_tunnel_token, mcp_obsidian_api_key"
        echo "as Hidden Custom Fields on Bitwarden item 'dotfiles/media-server'."
    fi
}

usage() {
    cat <<'EOF'
Usage: bw-helper.sh <command>

Commands:
  status         Check Bitwarden status, keychain cache, and expected items
  unlock         Log in (if needed), unlock, cache in OS keychain, and print BW_SESSION
  lock           Lock Bitwarden vault and clear cached keychain session
  ensure-ready   Reuse cached session (or log in/unlock) and create missing dotfiles/* items
  bootstrap      Create empty Secure Note placeholders for missing dotfiles/* items
  diff           Preview Bitwarden-backed dotfiles
  apply          Sync Bitwarden-backed dotfiles (SSH key + shell secrets)
  migrate-vault  Assist migrating legacy Ansible Vault secrets into Bitwarden
EOF
}

case "${1:-}" in
    status)        cmd_status ;;
    unlock)        cmd_unlock ;;
    lock)          cmd_lock ;;
    try-cached)    cmd_try_cached ;;
    ensure-ready)  cmd_ensure_ready ;;
    bootstrap)     cmd_bootstrap ;;
    diff)          cmd_chezmoi_secrets diff ;;
    apply)         cmd_chezmoi_secrets apply ;;
    migrate-vault) cmd_migrate_vault ;;
    -h|--help|"")  usage ;;
    *)
        echo "Unknown secrets command: $1" >&2
        usage >&2
        exit 2
        ;;
esac
