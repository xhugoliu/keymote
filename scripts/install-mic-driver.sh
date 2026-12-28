#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
DIST_BUNDLE="$REPO_ROOT/dist/KeymoteMic.driver"
INSTALL_PATH="/Library/Audio/Plug-Ins/HAL/KeymoteMic.driver"

if [[ ! -d "$DIST_BUNDLE" ]]; then
    "$SCRIPT_DIR/build-mic-driver.sh"
fi

echo "==> Installing $DIST_BUNDLE -> $INSTALL_PATH (requires administrator privileges)..."
sudo rm -rf "$INSTALL_PATH"
sudo ditto "$DIST_BUNDLE" "$INSTALL_PATH"
sudo chown -R root:wheel "$INSTALL_PATH"
sudo chmod -R a+rX,go-w "$INSTALL_PATH"

echo "==> Restarting coreaudiod..."
sudo launchctl kickstart -kp system/com.apple.audio.coreaudiod 2>/dev/null || sudo killall -9 coreaudiod

echo "==> Installed Keymote Remote Mic ($INSTALL_PATH). Select '遥控器麦' in Keymote menu bar."
