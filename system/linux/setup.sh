#!/usr/bin/env bash
set -euo pipefail

ENABLE_COSMIC="0"
for arg in "$@"; do
    case "$arg" in
        --enable-cosmic) ENABLE_COSMIC="1" ;;
        -h|--help)
            cat <<'EOF'
Usage: system/linux/setup.sh [--enable-cosmic]

Options:
  --enable-cosmic  Enable cosmic-greeter systemd unit
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

if [[ "$(uname -s)" != "Linux" ]]; then
    echo "This script only runs on Linux." >&2
    exit 1
fi

if command -v fc-cache >/dev/null 2>&1; then
    echo "Refreshing font cache..."
    fc-cache -f
fi

if [[ "$ENABLE_COSMIC" == "1" ]]; then
    echo "Enabling cosmic-greeter..."
    sudo systemctl enable cosmic-greeter
fi

echo "Linux system setup complete."
