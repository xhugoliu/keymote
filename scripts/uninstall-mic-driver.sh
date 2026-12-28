#!/usr/bin/env bash
set -euo pipefail

INSTALL_PATH="/Library/Audio/Plug-Ins/HAL/KeymoteMic.driver"

if [[ ! -d "$INSTALL_PATH" ]]; then
    echo "KeymoteMic.driver is not installed at $INSTALL_PATH."
    exit 0
fi

echo "==> Removing $INSTALL_PATH (requires administrator privileges)..."
sudo rm -rf "$INSTALL_PATH"

echo "==> Restarting coreaudiod..."
sudo launchctl kickstart -kp system/com.apple.audio.coreaudiod 2>/dev/null || sudo killall -9 coreaudiod

echo "==> Uninstalled KeymoteMic.driver."
