#!/usr/bin/env bash
set -euo pipefail

# Modern macOS defaults (only settings that still work and matter).
# Usage: system/macos/defaults.sh [--dry-run] [--with-sudo]

DRY_RUN="0"
WITH_SUDO="0"
for arg in "$@"; do
    case "$arg" in
        --dry-run)   DRY_RUN="1" ;;
        --with-sudo) WITH_SUDO="1" ;;
        -h|--help)
            echo "Usage: system/macos/defaults.sh [--dry-run] [--with-sudo]"
            exit 0
            ;;
        *) echo "Unknown option: $arg" >&2; exit 2 ;;
    esac
done

[[ "$(uname -s)" == "Darwin" ]] || { echo "macOS only." >&2; exit 1; }

run() {
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '[dry-run]'; printf ' %q' "$@"; printf '\n'
    else
        "$@"
    fi
}

# Finder
run defaults write com.apple.finder AppleShowAllFiles -bool true
run defaults write NSGlobalDomain AppleShowAllExtensions -bool true
run defaults write com.apple.finder FXPreferredViewStyle -string "Nlsv"
run defaults write com.apple.finder ShowPathbar -bool true
run defaults write com.apple.finder ShowStatusBar -bool true
run defaults write com.apple.finder _FXShowPosixPathInTitle -bool true
run defaults write com.apple.finder _FXSortFoldersFirst -bool true
run defaults write com.apple.finder FXDefaultSearchScope -string "SCcf"
run defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false
run defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true
run defaults write com.apple.desktopservices DSDontWriteUSBStores -bool true
run chflags nohidden "$HOME/Library"

# Dock & Hot Corner (Top-Left = Start Screen Saver)
run defaults write com.apple.dock autohide -bool true
run defaults write com.apple.dock autohide-delay -float 0
run defaults write com.apple.dock autohide-time-modifier -float 0
run defaults write com.apple.dock tilesize -int 36
run defaults write com.apple.dock show-recents -bool false
run defaults write com.apple.dock mineffect -string "scale"
run defaults write com.apple.dock minimize-to-application -bool true
run defaults write com.apple.dock wvous-tl-corner -int 5
run defaults write com.apple.dock wvous-tl-modifier -int 0

# Keyboard, Trackpad & Typing
run defaults write NSGlobalDomain KeyRepeat -int 2
run defaults write NSGlobalDomain InitialKeyRepeat -int 25
run defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false
run defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking -int 1
run defaults -currentHost write NSGlobalDomain com.apple.mouse.tapBehavior -int 1
run defaults write NSGlobalDomain com.apple.swipescrolldirection -bool false
run defaults write NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticDashSubstitutionEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticSpellingCorrectionEnabled -bool false

# General UI
run defaults write NSGlobalDomain AppleHighlightColor -string "0.764700 0.976500 0.568600"
run defaults write NSGlobalDomain AppleShowScrollBars -string "Always"
run defaults write com.apple.screencapture type -string "png"

# System-level (requires --with-sudo)
if [[ "$WITH_SUDO" == "1" ]]; then
    run sudo defaults write /Library/Preferences/FeatureFlags/Domain/UIKit.plist redesigned_text_cursor -dict-add Enabled -bool NO
    run sudo systemsetup -settimezone "Europe/Berlin"
    run sudo chflags nohidden /Volumes
fi

if [[ "$DRY_RUN" == "0" ]]; then
    killall Finder Dock SystemUIServer >/dev/null 2>&1 || true
    echo "macOS defaults applied."
fi
