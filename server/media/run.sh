#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) export PATH="$HOME/.local/bin:$PATH" ;;
esac

MODE="run"
EXTRA_ARGS=()

for arg in "$@"; do
    case "$arg" in
        --check)        EXTRA_ARGS+=(--check --diff) ;;
        --install-only) MODE="install" ;;
        -h|--help)
            cat <<'EOF'
Usage: server/media/run.sh [options] [ansible-playbook args...]

Options:
  --check         Dry-run with diff
  --install-only  Only install Ansible venv & Galaxy collections

Secrets are loaded at runtime from Bitwarden CLI (dotfiles/media-server and
dotfiles/ssh-ansible-gempir) via secrets/bw-helper.sh.
EOF
            exit 0
            ;;
        *)              EXTRA_ARGS+=("$arg") ;;
    esac
done

ensure_venv() {
    if [[ ! -x ".venv/bin/ansible-playbook" ]]; then
        if ! command -v uv >/dev/null 2>&1; then
            echo "Error: 'uv' is required to bootstrap the isolated Ansible virtualenv." >&2
            exit 1
        fi
        uv venv --python 3.12 .venv
        uv pip install --python .venv/bin/python ansible
    fi

    if [[ ! -d "collections/ansible_collections" ]]; then
        .venv/bin/ansible-galaxy collection install -r requirements.yml -p ./collections
    fi
}

ensure_venv
if [[ "$MODE" == "install" ]]; then
    echo "Media server Ansible environment ready."
    exit 0
fi

TMP_VARS=""
TMP_KEY=""
cleanup() {
    [[ -n "$TMP_VARS" ]] && rm -f "$TMP_VARS"
    [[ -n "$TMP_KEY" ]] && rm -f "$TMP_KEY"
}
trap cleanup EXIT

if ! command -v bw >/dev/null 2>&1; then
    echo "Error: Bitwarden CLI ('bw') is not installed. Run '../../bootstrap.sh' first." >&2
    exit 1
fi

BW_EXPORT="$("$SCRIPT_DIR/../../secrets/bw-helper.sh" ensure-ready)"
[[ -n "$BW_EXPORT" ]] && eval "$BW_EXPORT"

ANSIBLE_FLAGS=()
umask 077
TMP_VARS="$(mktemp)"
bw get item "dotfiles/media-server" | python3 -c '
import json, sys
item = json.load(sys.stdin)
out = {}
for field in item.get("fields") or []:
    name = field.get("name")
    value = field.get("value")
    if name and value is not None:
        out[name] = value
json.dump(out, sys.stdout)
' > "$TMP_VARS"
ANSIBLE_FLAGS+=(-e "@$TMP_VARS")

if [[ ! -f "$HOME/.ssh/id_ed25519_ansible_gempir" ]]; then
    TMP_KEY="$(mktemp)"
    bw get item "dotfiles/ssh-ansible-gempir" | python3 -c '
import json, sys
item = json.load(sys.stdin)
sys.stdout.write((item.get("notes") or "").strip() + "\n")
' > "$TMP_KEY"
    chmod 600 "$TMP_KEY"
    ANSIBLE_FLAGS+=(-e "ansible_ssh_private_key_file=$TMP_KEY")
fi

.venv/bin/ansible-playbook playbook.yml ${ANSIBLE_FLAGS[@]+"${ANSIBLE_FLAGS[@]}"} ${EXTRA_ARGS[@]+"${EXTRA_ARGS[@]}"}
