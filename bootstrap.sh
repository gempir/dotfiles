#!/usr/bin/env bash
set -euo pipefail

# Universal cross-platform bootstrap for macOS and Linux.
# Installs core dependencies (chezmoi + Bitwarden CLI) into ~/.local/bin without
# requiring Homebrew or root for the dotfiles runtime.
#
# Local usage:
#   ./bootstrap.sh [--apply] [--no-bw] [--with-skills] [--dry-run]
#
# Fresh-machine one-liner:
#   curl -fsSL https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.sh | bash

REPO_URL="${DOTFILES_REPO_URL:-https://github.com/gempir/dotfiles.git}"
LOCAL_BIN="$HOME/.local/bin"
EXPORT_PATH_ADDED="0"

APPLY="0"
INSTALL_BW="1"
DRY_RUN="0"
TARGET_DIR=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --apply)       APPLY="1" ;;
        --no-bw)       INSTALL_BW="0" ;;
        --dry-run)     DRY_RUN="1" ;;
        --dir)
            TARGET_DIR="${2:-}"
            shift
            ;;
        -h|--help)
            cat <<'EOF'
Usage: bootstrap.sh [options]

Options:
  --apply        Apply dotfiles & skills after init/diff without prompting
  --no-bw        Skip installing the Bitwarden CLI (bw)
  --dir <path>   Clone/use dotfiles at <path> (default: ~/dev/dotfiles)
  --dry-run      Print actions without installing or modifying anything
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
    esac
    shift
done

OS="$(uname -s)"
ARCH="$(uname -m)"

log()  { printf '==> %s\n' "$*"; }
warn() { printf 'Warning: %s\n' "$*" >&2; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }

run() {
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '[dry-run]'
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

case "$OS" in
    Darwin|Linux) ;;
    *)
        die "Unsupported OS '$OS'. On Windows, run bootstrap.ps1 in PowerShell."
        ;;
esac

# Ensure ~/.local/bin is created and active for this script
run mkdir -p "$LOCAL_BIN"
case ":$PATH:" in
    *":$LOCAL_BIN:"*) ;;
    *)
        export PATH="$LOCAL_BIN:$PATH"
        EXPORT_PATH_ADDED="1"
        ;;
esac

# Detect whether we're already running from inside a local clone
detect_repo_dir() {
    if [[ -n "$TARGET_DIR" ]]; then
        printf '%s\n' "$TARGET_DIR"
        return
    fi

    if [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" ]]; then
        local script_dir
        script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
        if [[ -f "$script_dir/.chezmoiroot" && -x "$script_dir/bin/dot" ]]; then
            printf '%s\n' "$script_dir"
            return
        fi
    fi

    printf '%s\n' "$HOME/dev/dotfiles"
}

DOTFILES_DIR="$(detect_repo_dir)"

install_linux_base_pkgs() {
    local missing=("$@")
    [[ ${#missing[@]} -eq 0 ]] && return 0

    log "Installing missing base tools on Linux: ${missing[*]}"
    if command -v apt-get >/dev/null 2>&1; then
        run sudo apt-get update
        run sudo apt-get install -y "${missing[@]}"
    elif command -v dnf >/dev/null 2>&1; then
        run sudo dnf install -y "${missing[@]}"
    elif command -v pacman >/dev/null 2>&1; then
        run sudo pacman -S --needed --noconfirm "${missing[@]}"
    elif command -v zypper >/dev/null 2>&1; then
        run sudo zypper install -y "${missing[@]}"
    elif command -v apk >/dev/null 2>&1; then
        run sudo apk add --no-cache "${missing[@]}"
    else
        die "Missing required tools (${missing[*]}) and no supported Linux package manager found."
    fi
}

ensure_base_tools() {
    local missing=()
    command -v curl >/dev/null 2>&1 || missing+=(curl)
    command -v git >/dev/null 2>&1 || missing+=(git)
    command -v python3 >/dev/null 2>&1 || missing+=(python3)

    if [[ ${#missing[@]} -eq 0 ]]; then
        return 0
    fi

    if [[ "$OS" == "Darwin" ]]; then
        log "Missing base tools on macOS (${missing[*]}). Installing Xcode Command Line Tools..."
        if [[ "$DRY_RUN" == "1" ]]; then
            echo "[dry-run] xcode-select --install"
            return 0
        fi
        xcode-select --install || true
        die "Finish the Xcode Command Line Tools prompt, then re-run bootstrap.sh."
    else
        install_linux_base_pkgs "${missing[@]}"
    fi
}

ensure_repo() {
    if [[ -d "$DOTFILES_DIR/.git" && -f "$DOTFILES_DIR/.chezmoiroot" ]]; then
        log "Using existing dotfiles repo at $DOTFILES_DIR"
        return 0
    fi

    if [[ -e "$DOTFILES_DIR" ]]; then
        die "Target directory $DOTFILES_DIR already exists and is not this dotfiles repo."
    fi

    log "Cloning $REPO_URL -> $DOTFILES_DIR"
    run mkdir -p "$(dirname "$DOTFILES_DIR")"
    run git clone "$REPO_URL" "$DOTFILES_DIR"
}

ensure_chezmoi() {
    if command -v chezmoi >/dev/null 2>&1; then
        log "chezmoi already installed ($(command -v chezmoi))"
        return 0
    fi

    log "Installing chezmoi into $LOCAL_BIN (no Homebrew required)..."
    if [[ "$DRY_RUN" == "1" ]]; then
        echo "[dry-run] sh -c \"\$(curl -fsLS https://get.chezmoi.io)\" -- -b \"$LOCAL_BIN\""
        return 0
    fi

    sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$LOCAL_BIN"
    log "Installed chezmoi: $("$LOCAL_BIN/chezmoi" --version)"
}

extract_zip_binary() {
    local zip_path="$1"
    local dest_dir="$2"

    if command -v unzip >/dev/null 2>&1; then
        unzip -qo "$zip_path" -d "$dest_dir"
    else
        python3 -m zipfile -e "$zip_path" "$dest_dir"
    fi
}

resolve_bitwarden_url() {
    local os_tag="$1"
    local is_arm64="$2"
    local redirect_url="https://vault.bitwarden.com/download/?app=cli&platform=${os_tag}"

    if [[ "$is_arm64" != "1" ]]; then
        printf '%s\n' "$redirect_url"
        return 0
    fi

    # Bitwarden's download redirect only serves x86_64; derive the matching
    # native arm64 release asset from the redirect Location header (no GitHub API rate limits).
    local location
    location="$(curl -fsSI "$redirect_url" | awk 'BEGIN{IGNORECASE=1} /^location:/ {gsub(/\r/, "", $2); print $2; exit}')"
    if [[ -z "$location" ]]; then
        return 1
    fi

    printf '%s\n' "${location/bw-bit-${os_tag}-/bw-bit-${os_tag}-arm64-}"
}

ensure_bitwarden_cli() {
    if [[ "$INSTALL_BW" != "1" ]]; then
        log "Skipping Bitwarden CLI (--no-bw)"
        return 0
    fi

    if command -v bw >/dev/null 2>&1; then
        if bw --version >/dev/null 2>&1; then
            log "Bitwarden CLI already installed ($(command -v bw))"
            return 0
        fi
        warn "Existing bw at $(command -v bw) cannot execute on $OS/$ARCH; reinstalling native binary..."
    fi

    local os_tag=""
    local is_arm64="0"
    case "$OS" in
        Darwin) os_tag="macos" ;;
        Linux)  os_tag="linux" ;;
    esac
    case "$ARCH" in
        arm64|aarch64) is_arm64="1" ;;
        x86_64|amd64)  is_arm64="0" ;;
        *)             os_tag="" ;;
    esac

    if [[ -n "$os_tag" ]]; then
        local arch_label="x86_64"
        [[ "$is_arm64" == "1" ]] && arch_label="arm64"

        log "Installing Bitwarden CLI (${os_tag}/${arch_label}) into $LOCAL_BIN..."
        if [[ "$DRY_RUN" == "1" ]]; then
            echo "[dry-run] resolve ${os_tag}/${arch_label} release asset -> extract bw -> \"$LOCAL_BIN/bw\""
            return 0
        fi

        local url
        url="$(resolve_bitwarden_url "$os_tag" "$is_arm64")" || die "Failed to resolve Bitwarden CLI download URL for ${os_tag}/${arch_label}."

        local tmp_dir
        tmp_dir="$(mktemp -d)"
        trap 'rm -rf "$tmp_dir"' RETURN
        curl -fsSL "$url" -o "$tmp_dir/bw.zip"
        extract_zip_binary "$tmp_dir/bw.zip" "$tmp_dir"
        chmod +x "$tmp_dir/bw"
        mv "$tmp_dir/bw" "$LOCAL_BIN/bw"
        # macOS ad-hoc/quarantine safety if downloaded via curl
        if [[ "$OS" == "Darwin" ]] && command -v xattr >/dev/null 2>&1; then
            xattr -d com.apple.quarantine "$LOCAL_BIN/bw" 2>/dev/null || true
        fi
        log "Installed Bitwarden CLI: $("$LOCAL_BIN/bw" --version)"
        return 0
    fi

    # Fallback for uncommon architectures via npm in user-space (~/.local)
    if command -v npm >/dev/null 2>&1; then
        log "$OS/$ARCH detected; installing @bitwarden/cli via npm into $HOME/.local..."
        run npm install --prefix "$HOME/.local" -g @bitwarden/cli
    else
        warn "Bitwarden does not publish a standalone $OS/$ARCH binary and npm is not installed."
        warn "Install Node.js/npm later and run: npm install --prefix \"\$HOME/.local\" -g @bitwarden/cli"
    fi
}

link_dot_cli() {
    local target="$LOCAL_BIN/dot"
    local src="$DOTFILES_DIR/bin/dot"
    if [[ -L "$target" && "$(readlink "$target")" == "$src" ]]; then
        return 0
    fi
    log "Linking $target -> $src"
    run ln -sf "$src" "$target"
}

init_and_preview() {
    if [[ "$DRY_RUN" == "1" ]]; then
        echo "[dry-run] $DOTFILES_DIR/bin/dot init"
        echo "[dry-run] $DOTFILES_DIR/bin/dot diff"
        if [[ "$APPLY" == "1" ]]; then
            echo "[dry-run] $DOTFILES_DIR/bin/dot apply"
        fi
        return 0
    fi

    if [[ ! -f "$HOME/.config/chezmoi/chezmoi.toml" ]]; then
        log "Initializing machine profile..."
        if [[ -t 0 ]]; then
            "$DOTFILES_DIR/bin/dot" init
        else
            log "Non-interactive stdin detected; initializing with defaults (edit ~/.config/chezmoi/chezmoi.toml anytime)."
            "$DOTFILES_DIR/bin/dot" init --promptDefaults
        fi
    else
        log "Existing chezmoi profile found at ~/.config/chezmoi/chezmoi.toml"
    fi

    # If Bitwarden secrets are enabled, log in / unlock / create missing items once
    # so both `dot diff` and `dot apply` reuse the same session without re-prompting.
    if "$DOTFILES_DIR/bin/dot" secrets status >/dev/null 2>&1; then
        if chezmoi --source "$DOTFILES_DIR" data 2>/dev/null | python3 -c 'import json,sys; sys.exit(0 if json.load(sys.stdin).get("secrets",{}).get("bitwarden") else 1)' 2>/dev/null; then
            local bw_export
            bw_export="$("$DOTFILES_DIR/secrets/bw-helper.sh" ensure-ready)"
            if [[ -n "$bw_export" ]]; then
                eval "$bw_export"
            fi
        fi
    fi

    log "Previewing changes (dot diff)..."
    "$DOTFILES_DIR/bin/dot" diff || true

    if [[ "$APPLY" == "1" ]]; then
        log "Applying dotfiles and syncing agent skills..."
        "$DOTFILES_DIR/bin/dot" apply
    elif [[ -t 0 ]]; then
        printf '\nApply these dotfiles now? [y/N] '
        local reply=""
        read -r reply
        if [[ "$reply" =~ ^[Yy]$ ]]; then
            "$DOTFILES_DIR/bin/dot" apply
        else
            log "Skipped apply. Review anytime with 'dot diff' and run 'dot apply'."
        fi
    else
        log "Re-run with '--apply' or run '$DOTFILES_DIR/bin/dot apply' after reviewing the diff."
    fi
}

ensure_base_tools
ensure_repo
ensure_chezmoi
ensure_bitwarden_cli
link_dot_cli
init_and_preview

echo ""
log "Bootstrap complete!"
if [[ "$EXPORT_PATH_ADDED" == "1" ]]; then
    echo "Restart your shell (or run: export PATH=\"\$HOME/.local/bin:\$PATH\") to use 'dot', 'chezmoi', and 'bw'."
fi
