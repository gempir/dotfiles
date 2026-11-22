#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Detect OS
detect_os() {
    case "$(uname -s)" in
        Darwin)
            echo "macos"
            ;;
        Linux)
            echo "linux"
            ;;
        *)
            echo "unknown"
            ;;
    esac
}

OS=$(detect_os)

# Define source paths based on OS
case "$OS" in
    macos)
        CHATTERINO_DIR="$HOME/Library/Application Support/chatterino/Settings"
        ZED_DIR="$HOME/.config/zed"
        ;;
    linux)
        CHATTERINO_DIR="$HOME/.local/share/chatterino/Settings"
        ZED_DIR="$HOME/.config/zed"
        ;;
    *)
        echo "Unsupported OS: $OS"
        exit 1
        ;;
esac

# Define destination paths in the repository
REPO_CHATTERINO_DIR="$SCRIPT_DIR/files/chatterino"
REPO_ZED_DIR="$SCRIPT_DIR/files/zed"

# True when input and output resolve to the same inode (e.g. live path is a
# symlink into the repo). Redirecting onto output would truncate input first.
same_file() {
    local input="$1"
    local output="$2"

    if [ ! -e "$input" ] || [ ! -e "$output" ]; then
        return 1
    fi

    local input_id output_id
    input_id="$(stat -f '%d:%i' "$input" 2>/dev/null || stat -c '%d:%i' "$input")"
    output_id="$(stat -f '%d:%i' "$output" 2>/dev/null || stat -c '%d:%i' "$output")"
    [ "$input_id" = "$output_id" ]
}

# Write jq output via a temp file so symlink sources are not truncated.
jq_to_file() {
    local filter="$1"
    local input="$2"
    local output="$3"
    local tmp

    mkdir -p "$(dirname "$output")"
    tmp="$(mktemp)"
    # shellcheck disable=SC2016
    if ! jq "$filter" "$input" > "$tmp"; then
        rm -f "$tmp"
        return 1
    fi
    mv "$tmp" "$output"
}

# Filter JSON function - removes specified keys and replaces with {}
# Usage: filter_json <input_file> <output_file> <key1> [key2] ...
filter_json() {
    local input="$1"
    local output="$2"
    shift 2
    local keys=("$@")
    
    if [ ! -f "$input" ] && [ ! -L "$input" ]; then
        echo "Warning: Source file not found: $input"
        return 1
    fi
    
    # Build jq filter to replace specified keys with {}
    local jq_filter="."
    for key in "${keys[@]}"; do
        jq_filter="$jq_filter | .${key} = {}"
    done
    
    jq_to_file "$jq_filter" "$input" "$output"
    echo "Imported: $input -> $output (filtered keys: ${keys[*]})"
}

# Copy JSON function - copies without filtering
copy_json() {
    local input="$1"
    local output="$2"
    
    if [ ! -f "$input" ] && [ ! -L "$input" ]; then
        echo "Warning: Source file not found: $input"
        return 1
    fi

    if same_file "$input" "$output"; then
        echo "Skipped (already linked): $input -> $output"
        return 0
    fi
    
    mkdir -p "$(dirname "$output")"
    cp "$input" "$output"
    echo "Imported: $input -> $output"
}

# Ensure destination directories exist
mkdir -p "$REPO_CHATTERINO_DIR"
mkdir -p "$REPO_ZED_DIR"

echo "Importing configuration files for $OS..."
echo ""

# Import Chatterino files
copy_json "$CHATTERINO_DIR/commands.json" "$REPO_CHATTERINO_DIR/commands.json"
copy_json "$CHATTERINO_DIR/window-layout.json" "$REPO_CHATTERINO_DIR/window-layout.json"

# Import Chatterino settings.json with accounts filtered out
filter_json "$CHATTERINO_DIR/settings.json" "$REPO_CHATTERINO_DIR/settings.json" "accounts"

# Import Zed settings.json (no filtering needed currently)
copy_json "$ZED_DIR/settings.json" "$REPO_ZED_DIR/settings.json"

echo ""
echo "Import complete!"
