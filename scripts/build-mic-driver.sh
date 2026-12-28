#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_DIR="$REPO_ROOT/Drivers/KeymoteMic"
OUT_BUNDLE="$REPO_ROOT/dist/KeymoteMic.driver"

DEFAULT_CERT="Keymote Local Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if [[ -n "${KEYMOTE_CODESIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$KEYMOTE_CODESIGN_IDENTITY"
elif security find-certificate -c "$DEFAULT_CERT" "$KEYCHAIN" >/dev/null 2>&1; then
    SIGN_IDENTITY="$DEFAULT_CERT"
else
    SIGN_IDENTITY="-"
fi

echo "==> Building KeymoteMic.driver (MIT AudioServerPlugIn)..."
rm -rf "$OUT_BUNDLE"
mkdir -p "$OUT_BUNDLE/Contents/MacOS"
cp "$SRC_DIR/Info.plist" "$OUT_BUNDLE/Contents/Info.plist"

SDK_PATH="$(xcrun --show-sdk-path)"
ARCH="$(uname -m)"

clang \
    -arch "$ARCH" \
    -mmacosx-version-min=14.0 \
    -isysroot "$SDK_PATH" \
    -O2 -Wall -Wextra -Werror \
    -bundle \
    -fvisibility=hidden \
    -framework CoreFoundation \
    -framework CoreAudio \
    -o "$OUT_BUNDLE/Contents/MacOS/KeymoteMic" \
    "$SRC_DIR/KeymoteMicDriver.c"

echo "==> Signing $OUT_BUNDLE (identity: $SIGN_IDENTITY)..."
codesign --force --deep --sign "$SIGN_IDENTITY" "$OUT_BUNDLE"
codesign --verify --deep --strict "$OUT_BUNDLE"

echo "==> Built: $OUT_BUNDLE"
