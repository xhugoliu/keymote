#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
INSTALL_PATH="/Library/Audio/Plug-Ins/HAL/KeymoteMic.driver"

# Support both pre-built bundled installs (inside Keymote.app/Contents/Resources/Drivers/ or
# extracted KeymoteMic-*.zip) and source-tree installs (./scripts/install-mic-driver.sh).
if [[ -d "$SCRIPT_DIR/KeymoteMic.driver" ]]; then
    DRIVER_BUNDLE="$SCRIPT_DIR/KeymoteMic.driver"
else
    REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
    DRIVER_BUNDLE="$REPO_ROOT/dist/KeymoteMic.driver"
    if [[ ! -d "$DRIVER_BUNDLE" ]]; then
        "$SCRIPT_DIR/build-mic-driver.sh" "$DRIVER_BUNDLE"
    fi
fi

echo "==> Installing $DRIVER_BUNDLE -> $INSTALL_PATH (requires administrator privileges)..."
sudo rm -rf "$INSTALL_PATH"
sudo ditto "$DRIVER_BUNDLE" "$INSTALL_PATH"
sudo chown -R root:wheel "$INSTALL_PATH"
sudo chmod -R a+rX,go-w "$INSTALL_PATH"
sudo xattr -dr com.apple.quarantine "$INSTALL_PATH" 2>/dev/null || true

echo "==> Restarting coreaudiod..."
sudo launchctl kickstart -kp system/com.apple.audio.coreaudiod 2>/dev/null || sudo killall -9 coreaudiod

echo "==> Installed Keymote Remote Mic ($INSTALL_PATH). Select 'Remote Mic' / '遥控器麦' in Keymote."
