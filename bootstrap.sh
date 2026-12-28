#!/usr/bin/env bash
set -euo pipefail

# Cross-platform bootstrap for macOS & Linux (no Homebrew required).
# Local:  ./bootstrap.sh [--apply] [--no-bw] [--dry-run]
# Remote: curl -fsSL https://raw.githubusercontent.com/gempir/dotfiles/main/bootstrap.sh | bash

REPO_URL="${DOTFILES_REPO_URL:-https://github.com/gempir/dotfiles.git}"
LOCAL_BIN="$HOME/.local/bin"
APPLY="0" INSTALL_BW="1" DRY_RUN="0" TARGET_DIR=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --apply)   APPLY="1" ;;
        --no-bw)   INSTALL_BW="0" ;;
        --dry-run) DRY_RUN="1" ;;
        --dir)     TARGET_DIR="${2:-}"; shift ;;
        -h|--help) echo "Usage: bootstrap.sh [--apply] [--no-bw] [--dir <path>] [--dry-run]"; exit 0 ;;
        *)         echo "Unknown option: $1" >&2; exit 2 ;;
    esac
    shift
done

OS="$(uname -s)"
ARCH="$(uname -m)"
log()  { printf '==> %s\n' "$*"; }
die()  { printf 'Error: %s\n' "$*" >&2; exit 1; }
run()  { if [[ "$DRY_RUN" == "1" ]]; then printf '[dry-run]'; printf ' %q' "$@"; printf '\n'; else "$@"; fi; }

[[ "$OS" == "Darwin" || "$OS" == "Linux" ]] || die "Unsupported OS: $OS"
run mkdir -p "$LOCAL_BIN"
case ":$PATH:" in *":$LOCAL_BIN:"*) ;; *) export PATH="$LOCAL_BIN:$PATH" ;; esac

if [[ -n "$TARGET_DIR" ]]; then
    DOTFILES_DIR="$TARGET_DIR"
elif [[ -n "${BASH_SOURCE[0]:-}" && -f "${BASH_SOURCE[0]}" && -f "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/.chezmoiroot" ]]; then
    DOTFILES_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
else
    DOTFILES_DIR="$HOME/dev/dotfiles"
fi

# 1. Base tools (curl, git, python3)
missing=()
for cmd in curl git python3; do command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd"); done
if [[ ${#missing[@]} -gt 0 ]]; then
    if [[ "$OS" == "Darwin" ]]; then
        run xcode-select --install || true
        [[ "$DRY_RUN" == "1" ]] || die "Finish installing Xcode Command Line Tools, then re-run bootstrap.sh."
    elif command -v apt-get >/dev/null 2>&1; then run sudo apt-get update && run sudo apt-get install -y "${missing[@]}"
    elif command -v dnf >/dev/null 2>&1; then     run sudo dnf install -y "${missing[@]}"
    elif command -v pacman >/dev/null 2>&1; then  run sudo pacman -S --needed --noconfirm "${missing[@]}"
    elif command -v apk >/dev/null 2>&1; then     run sudo apk add --no-cache "${missing[@]}"
    else die "Install missing tools (${missing[*]}) and re-run."
    fi
fi

# 2. Clone repo if needed
if [[ ! -f "$DOTFILES_DIR/.chezmoiroot" ]]; then
    log "Cloning $REPO_URL -> $DOTFILES_DIR"
    run mkdir -p "$(dirname "$DOTFILES_DIR")"
    run git clone "$REPO_URL" "$DOTFILES_DIR"
fi

# 3. Install chezmoi into ~/.local/bin
if ! command -v chezmoi >/dev/null 2>&1; then
    log "Installing chezmoi into $LOCAL_BIN..."
    if [[ "$DRY_RUN" == "1" ]]; then
        echo "[dry-run] install chezmoi via https://get.chezmoi.io -> $LOCAL_BIN"
    else
        sh -c "$(curl -fsLS https://get.chezmoi.io)" -- -b "$LOCAL_BIN"
    fi
fi

# 4. Install native-arch Bitwarden CLI (bw) into ~/.local/bin
if [[ "$INSTALL_BW" == "1" ]] && ! { command -v bw >/dev/null 2>&1 && bw --version >/dev/null 2>&1; }; then
    os_tag="linux"; [[ "$OS" == "Darwin" ]] && os_tag="macos"
    is_arm64="0"; [[ "$ARCH" == "arm64" || "$ARCH" == "aarch64" ]] && is_arm64="1"
    log "Installing Bitwarden CLI (${os_tag}/${ARCH}) into $LOCAL_BIN..."
    if [[ "$DRY_RUN" == "1" ]]; then
        echo "[dry-run] download native bw -> $LOCAL_BIN/bw"
    else
        url="https://vault.bitwarden.com/download/?app=cli&platform=${os_tag}"
        if [[ "$is_arm64" == "1" ]]; then
            loc="$(curl -fsSI "$url" | awk 'BEGIN{IGNORECASE=1} /^location:/ {gsub(/\r/,"",$2); print $2; exit}')"
            url="${loc/bw-bit-${os_tag}-/bw-bit-${os_tag}-arm64-}"
        fi
        tmp_dir="$(mktemp -d)"
        trap 'rm -rf "$tmp_dir"' EXIT
        curl -fsSL "$url" -o "$tmp_dir/bw.zip"
        if command -v unzip >/dev/null 2>&1; then unzip -qo "$tmp_dir/bw.zip" -d "$tmp_dir"; else python3 -m zipfile -e "$tmp_dir/bw.zip" "$tmp_dir"; fi
        chmod +x "$tmp_dir/bw"
        mv "$tmp_dir/bw" "$LOCAL_BIN/bw"
        [[ "$OS" == "Darwin" ]] && xattr -d com.apple.quarantine "$LOCAL_BIN/bw" 2>/dev/null || true
    fi
fi

# 5. Link global `dotf`, init profile, preview diff, and apply
run ln -sf "$DOTFILES_DIR/bin/dotf" "$LOCAL_BIN/dotf"
if [[ "$DRY_RUN" == "1" ]]; then
    echo "[dry-run] dotf init && dotf diff"
    exit 0
fi

if [[ ! -f "$HOME/.config/chezmoi/chezmoi.toml" ]]; then
    if [[ -t 0 ]]; then "$DOTFILES_DIR/bin/dotf" init; else "$DOTFILES_DIR/bin/dotf" init --promptDefaults; fi
fi

"$DOTFILES_DIR/bin/dotf" diff || true
if [[ "$APPLY" == "1" ]]; then
    "$DOTFILES_DIR/bin/dotf" apply
elif [[ -t 0 ]]; then
    printf '\nApply now? [y/N] '; read -r reply
    [[ "$reply" =~ ^[Yy]$ ]] && "$DOTFILES_DIR/bin/dotf" apply
fi
log "Done."
