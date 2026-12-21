#!/usr/bin/env bash
set -euo pipefail

PROBE_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$PROBE_DIR/../.." && pwd)"
APP_DIR="$REPO_ROOT/dist/Keymote HID Probe.app"
EXPORT_DIR="$REPO_ROOT/docs/experiments"

mkdir -p "$APP_DIR/Contents/MacOS" "$REPO_ROOT/.build/hid-probe-module-cache"

xcrun swiftc -swift-version 6 -O \
  -module-cache-path "$REPO_ROOT/.build/hid-probe-module-cache" \
  -framework AppKit -framework SwiftUI -framework IOKit -framework Combine \
  "$PROBE_DIR/Sources/HIDModel.swift" \
  "$PROBE_DIR/Sources/HIDMonitor.swift" \
  "$PROBE_DIR/Sources/ProbeStore.swift" \
  "$PROBE_DIR/Sources/RemoteSchematicView.swift" \
  "$PROBE_DIR/Sources/ContentView.swift" \
  "$PROBE_DIR/Sources/ProbeApp.swift" \
  -o "$APP_DIR/Contents/MacOS/keymote-hid-probe"

python3 - "$APP_DIR/Contents/Info.plist" "$EXPORT_DIR" <<'PY'
import plistlib, sys

with open(sys.argv[1], "wb") as f:
    plistlib.dump({
        "CFBundleIdentifier": "com.xhugoliu.keymote.hid-probe",
        "CFBundleName": "Keymote HID Probe",
        "CFBundleDisplayName": "Keymote HID Probe",
        "CFBundleExecutable": "keymote-hid-probe",
        "CFBundlePackageType": "APPL",
        "CFBundleVersion": "1",
        "CFBundleShortVersionString": "0.1.0",
        "LSMinimumSystemVersion": "14.0",
        "NSHighResolutionCapable": True,
        "NSPrincipalClass": "NSApplication",
        "ProbeExportDirectory": sys.argv[2],
    }, f)
PY

codesign --force --sign - "$APP_DIR"
"$APP_DIR/Contents/MacOS/keymote-hid-probe" --self-test
printf '%s\n' "$APP_DIR"
