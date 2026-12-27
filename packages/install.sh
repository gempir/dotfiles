#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

ACTION="${1:-install}"
shift || true

INCLUDE_WORK="0"
for arg in "$@"; do
    case "$arg" in
        --work) INCLUDE_WORK="1" ;;
        -h|--help)
            cat <<'EOF'
Usage: packages/install.sh [install|dump] [--work]

Commands:
  install [--work]  Install missing packages without upgrading existing ones
  dump              Print currently installed Homebrew packages (macOS)
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

OS="$(uname -s)"

case "$OS" in
    Darwin)
        if ! command -v brew >/dev/null 2>&1; then
            echo "Homebrew is not installed. Installing Homebrew..."
            /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
            eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /usr/local/bin/brew shellenv)"
        fi

        if [[ "$ACTION" == "dump" ]]; then
            brew bundle dump --file=- --describe
            exit 0
        fi

        echo "Installing macOS packages from Brewfile (without upgrading existing packages)..."
        brew bundle --no-upgrade --file="$SCRIPT_DIR/Brewfile"

        if [[ "$INCLUDE_WORK" == "1" && -f "$SCRIPT_DIR/Brewfile.work" ]]; then
            echo "Installing work packages from Brewfile.work..."
            brew bundle --no-upgrade --file="$SCRIPT_DIR/Brewfile.work"
        fi
        ;;
    Linux)
        if [[ "$ACTION" == "dump" ]]; then
            echo "Package dump is currently implemented for Homebrew on macOS." >&2
            exit 1
        fi

        mapfile -t pkgs < <(grep -Ev '^\s*(#|$)' "$SCRIPT_DIR/linux.txt")
        if command -v apt-get >/dev/null 2>&1; then
            sudo apt-get update
            sudo apt-get install -y "${pkgs[@]}"
        elif command -v dnf >/dev/null 2>&1; then
            sudo dnf install -y "${pkgs[@]}"
        elif command -v pacman >/dev/null 2>&1; then
            sudo pacman -S --needed --noconfirm "${pkgs[@]}"
        else
            echo "Unsupported Linux package manager. Install manually: ${pkgs[*]}" >&2
            exit 1
        fi
        ;;
    *)
        echo "Unsupported OS for packages/install.sh: $OS" >&2
        exit 1
        ;;
esac
