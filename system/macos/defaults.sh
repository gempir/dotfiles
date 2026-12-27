#!/usr/bin/env bash
set -euo pipefail

# Declarative, idempotent macOS system defaults.
# Usage:
#   system/macos/defaults.sh [--dry-run] [--with-sudo]

DRY_RUN="0"
WITH_SUDO="0"

for arg in "$@"; do
    case "$arg" in
        --dry-run)   DRY_RUN="1" ;;
        --with-sudo) WITH_SUDO="1" ;;
        -h|--help)
            cat <<'EOF'
Usage: system/macos/defaults.sh [--dry-run] [--with-sudo]

Options:
  --dry-run    Print defaults commands without executing them
  --with-sudo  Also apply system-level settings requiring sudo (pmset, timezone,
               login window, HiDPI, UIKit cursor flag, /Volumes visibility)
EOF
            exit 0
            ;;
        *)
            echo "Unknown option: $arg" >&2
            exit 2
            ;;
    esac
done

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "This script only runs on macOS." >&2
    exit 1
fi

run() {
    if [[ "$DRY_RUN" == "1" ]]; then
        printf '[dry-run]'
        printf ' %q' "$@"
        printf '\n'
    else
        "$@"
    fi
}

# Tunable preferences
HIGHLIGHT_COLOR="0.764700 0.976500 0.568600" # Green
LANGUAGE="en"
LOCALE="de_DE@currency=EUR"
MEASUREMENT_UNITS="Centimeters"
METRIC_UNITS="true"
TIMEZONE="Europe/Berlin"
SCREENSHOT_FORMAT="png"

echo "Closing System Settings to prevent overrides..."
run osascript -e 'tell application "System Settings" to quit' 2>/dev/null || true

# ------------------------------------------------------------------------------
# General UI / UX
# ------------------------------------------------------------------------------
run defaults write com.apple.universalaccess reduceTransparency -bool true
run defaults write NSGlobalDomain AppleHighlightColor -string "$HIGHLIGHT_COLOR"
run defaults write NSGlobalDomain NSTableViewDefaultSizeMode -int 2
run defaults write NSGlobalDomain AppleShowScrollBars -string "Always"
run defaults write NSGlobalDomain NSUseAnimatedFocusRing -bool false
run defaults write NSGlobalDomain NSWindowResizeTime -float 0.001
run defaults write NSGlobalDomain NSNavPanelExpandedStateForSaveMode -bool true
run defaults write NSGlobalDomain NSNavPanelExpandedStateForSaveMode2 -bool true
run defaults write NSGlobalDomain PMPrintingExpandedStateForPrint -bool true
run defaults write NSGlobalDomain PMPrintingExpandedStateForPrint2 -bool true
run defaults write NSGlobalDomain NSDocumentSaveNewDocumentsToCloud -bool false
run defaults write com.apple.print.PrintingPrefs "Quit When Finished" -bool true
run defaults write com.apple.LaunchServices LSQuarantine -bool false
run defaults write NSGlobalDomain NSTextShowsControlCharacters -bool true
run defaults write com.apple.systempreferences NSQuitAlwaysKeepsWindows -bool false
run defaults write NSGlobalDomain NSDisableAutomaticTermination -bool true
run defaults write com.apple.helpviewer DevMode -bool true

# Disable smart substitutions & autocorrect
run defaults write NSGlobalDomain NSAutomaticCapitalizationEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticDashSubstitutionEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticPeriodSubstitutionEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticQuoteSubstitutionEnabled -bool false
run defaults write NSGlobalDomain NSAutomaticSpellingCorrectionEnabled -bool false

# ------------------------------------------------------------------------------
# Trackpad, Mouse, Keyboard, Locale
# ------------------------------------------------------------------------------
run defaults write com.apple.driver.AppleBluetoothMultitouch.trackpad Clicking -int 1
run defaults -currentHost write NSGlobalDomain com.apple.mouse.tapBehavior -int 1
run defaults write NSGlobalDomain com.apple.mouse.tapBehavior -int 1
run defaults write NSGlobalDomain com.apple.swipescrolldirection -bool false
run defaults write com.apple.BluetoothAudioAgent "Apple Bitpool Min (editable)" -int 40
run defaults write NSGlobalDomain AppleKeyboardUIMode -int 3
run defaults write NSGlobalDomain ApplePressAndHoldEnabled -bool false
run defaults write NSGlobalDomain KeyRepeat -int 2
run defaults write NSGlobalDomain InitialKeyRepeat -int 25

run defaults write NSGlobalDomain AppleLanguages -array "$LANGUAGE"
run defaults write NSGlobalDomain AppleLocale -string "$LOCALE"
run defaults write NSGlobalDomain AppleMeasurementUnits -string "$MEASUREMENT_UNITS"
run defaults write NSGlobalDomain AppleMetricUnits -bool "$METRIC_UNITS"

# ------------------------------------------------------------------------------
# Screen
# ------------------------------------------------------------------------------
run defaults write com.apple.screencapture type -string "$SCREENSHOT_FORMAT"
run defaults write NSGlobalDomain AppleFontSmoothing -int 1

# ------------------------------------------------------------------------------
# Finder
# ------------------------------------------------------------------------------
run defaults write com.apple.finder QuitMenuItem -bool true
run defaults write com.apple.finder DisableAllAnimations -bool true
run defaults write com.apple.finder NewWindowTarget -string "PfHm"
run defaults write com.apple.finder FXPreferredViewStyle -string "Nlsv"
run defaults write com.apple.finder FXDefaultSearchScope -string "SCcf"
run defaults write com.apple.finder AppleShowAllFiles -bool true
run defaults write NSGlobalDomain AppleShowAllExtensions -bool true
run defaults write com.apple.finder ShowStatusBar -bool true
run defaults write com.apple.finder ShowPathbar -bool true
run defaults write com.apple.finder _FXShowPosixPathInTitle -bool true
run defaults write com.apple.finder _FXSortFoldersFirst -bool true
run defaults write com.apple.finder FXEnableExtensionChangeWarning -bool false
run defaults write NSGlobalDomain com.apple.springing.enabled -bool true
run defaults write NSGlobalDomain com.apple.springing.delay -float 0
run defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true
run defaults write com.apple.desktopservices DSDontWriteUSBStores -bool true
run defaults write com.apple.frameworks.diskimages skip-verify -bool true
run defaults write com.apple.frameworks.diskimages skip-verify-locked -bool true
run defaults write com.apple.frameworks.diskimages skip-verify-remote -bool true
run defaults write com.apple.frameworks.diskimages auto-open-ro-root -bool true
run defaults write com.apple.frameworks.diskimages auto-open-rw-root -bool true
run defaults write com.apple.finder OpenWindowForNewRemovableDisk -bool true
run defaults write com.apple.finder WarnOnEmptyTrash -bool false
run defaults write com.apple.NetworkBrowser BrowseAllInterfaces -bool true
run chflags nohidden "$HOME/Library"

# ------------------------------------------------------------------------------
# Dock & Hot Corners
# ------------------------------------------------------------------------------
run defaults write com.apple.dock mouse-over-hilite-stack -bool true
run defaults write com.apple.dock tilesize -int 36
run defaults write com.apple.dock mineffect -string "scale"
run defaults write com.apple.dock minimize-to-application -bool true
run defaults write com.apple.dock enable-spring-load-actions-on-all-items -bool true
run defaults write com.apple.dock show-process-indicators -bool true
run defaults write com.apple.dock launchanim -bool false
run defaults write com.apple.dock expose-animation-duration -float 0.1
run defaults write com.apple.dock expose-group-by-app -bool false
run defaults write com.apple.dock mru-spaces -bool false
run defaults write com.apple.dock autohide-delay -float 0
run defaults write com.apple.dock autohide-time-modifier -float 0
run defaults write com.apple.dock autohide -bool true
run defaults write com.apple.dock showhidden -bool true
run defaults write com.apple.dock show-recents -bool false

# Hot corners: Top-Left = Start Screen Saver (5), others = No-op (0)
run defaults write com.apple.dock wvous-tl-corner -int 5
run defaults write com.apple.dock wvous-tl-modifier -int 0
run defaults write com.apple.dock wvous-tr-corner -int 0
run defaults write com.apple.dock wvous-tr-modifier -int 0
run defaults write com.apple.dock wvous-bl-corner -int 0
run defaults write com.apple.dock wvous-bl-modifier -int 0
run defaults write com.apple.dock wvous-br-corner -int 0
run defaults write com.apple.dock wvous-br-modifier -int 0

# ------------------------------------------------------------------------------
# Spotlight, Time Machine, Activity Monitor, Built-in Apps
# ------------------------------------------------------------------------------
run defaults write com.apple.TimeMachine DoNotOfferNewDisksForBackup -bool true

run defaults write com.apple.ActivityMonitor OpenMainWindow -bool true
run defaults write com.apple.ActivityMonitor IconType -int 5
run defaults write com.apple.ActivityMonitor ShowCategory -int 0
run defaults write com.apple.ActivityMonitor SortColumn -string "CPUUsage"
run defaults write com.apple.ActivityMonitor SortDirection -int 0

run defaults write com.apple.TextEdit RichText -int 0
run defaults write com.apple.TextEdit PlainTextEncoding -int 4
run defaults write com.apple.TextEdit PlainTextEncodingForWrite -int 4
run defaults write com.apple.DiskUtility DUDebugMenuEnabled -bool true
run defaults write com.apple.DiskUtility advanced-image-options -bool true
run defaults write com.apple.QuickTimePlayerX MGPlayMovieOnOpen -bool true

run defaults write com.apple.appstore WebKitDeveloperExtras -bool true
run defaults write com.apple.appstore ShowDebugMenu -bool true
run defaults write com.apple.SoftwareUpdate AutomaticCheckEnabled -bool true
run defaults write com.apple.SoftwareUpdate ScheduleFrequency -int 1
run defaults write com.apple.SoftwareUpdate AutomaticDownload -int 1
run defaults write com.apple.SoftwareUpdate CriticalUpdateInstall -int 1
run defaults write com.apple.commerce AutoUpdate -bool true
run defaults write com.apple.commerce AutoUpdateRestartRequired -bool true
run defaults -currentHost write com.apple.ImageCapture disableHotPlug -bool true

# ------------------------------------------------------------------------------
# System-level settings (require --with-sudo)
# ------------------------------------------------------------------------------
if [[ "$WITH_SUDO" == "1" ]]; then
    echo "Applying system-level settings (sudo)..."
    run sudo defaults write /Library/Preferences/com.apple.loginwindow AdminHostInfo -string HostName
    run sudo defaults write /Library/Preferences/com.apple.loginwindow showInputMenu -bool true
    run sudo defaults write /Library/Preferences/com.apple.windowserver DisplayResolutionEnabled -bool true
    # Disable macOS redesigned input-source indicator on cursor
    run sudo defaults write /Library/Preferences/FeatureFlags/Domain/UIKit.plist redesigned_text_cursor -dict-add Enabled -bool NO
    run sudo systemsetup -settimezone "$TIMEZONE"
    run sudo systemsetup -setrestartfreeze on
    run sudo pmset -a lidwake 1
    run sudo pmset -a autorestart 1
    run sudo pmset -a displaysleep 15
    run sudo pmset -c sleep 0
    run sudo pmset -b sleep 5
    run sudo pmset -a standbydelay 86400
    run sudo chflags nohidden /Volumes
else
    echo "Skipped sudo system settings (pass --with-sudo to include them)."
fi

if [[ "$DRY_RUN" == "0" ]]; then
    for app in Finder Dock SystemUIServer; do
        killall "$app" >/dev/null 2>&1 || true
    done
    echo "macOS defaults applied. Some changes require a logout or restart."
fi
