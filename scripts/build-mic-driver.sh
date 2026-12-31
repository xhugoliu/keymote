#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC_DIR="$REPO_ROOT/Drivers/KeymoteMic"
OUT_BUNDLE="${1:-$REPO_ROOT/dist/KeymoteMic.driver}"

DEFAULT_CERT="Keymote Local Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

SIGN_IDENTITY="${CODESIGN_IDENTITY:-${KEYMOTE_CODESIGN_IDENTITY:-}}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    if security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -Fq "\"$DEFAULT_CERT\""; then
        SIGN_IDENTITY="$DEFAULT_CERT"
    else
        SIGN_IDENTITY="-"
    fi
fi

BUILD_ARCHS="${BUILD_ARCHS:-$(uname -m)}"
ARCH_FLAGS=()
read -r -a ARCH_ARRAY <<< "$BUILD_ARCHS"
for arch in "${ARCH_ARRAY[@]}"; do
    if [[ -n "$arch" ]]; then
        ARCH_FLAGS+=(-arch "$arch")
    fi
done

echo "==> Building KeymoteMic.driver (MIT AudioServerPlugIn, archs=${BUILD_ARCHS})..."
rm -rf "$OUT_BUNDLE"
mkdir -p "$OUT_BUNDLE/Contents/MacOS"
cp "$SRC_DIR/Info.plist" "$OUT_BUNDLE/Contents/Info.plist"

SDK_PATH="$(xcrun --show-sdk-path)"

clang \
    "${ARCH_FLAGS[@]}" \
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
SIGN_ARGS=(--force --sign "$SIGN_IDENTITY")
if [[ -n "${CODESIGN_KEYCHAIN:-}" ]]; then
    SIGN_ARGS+=(--keychain "$CODESIGN_KEYCHAIN")
fi
if [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then
    SIGN_ARGS+=(--timestamp)
fi
codesign "${SIGN_ARGS[@]}" "$OUT_BUNDLE"
codesign --verify --deep --strict "$OUT_BUNDLE"

echo "==> Built: $OUT_BUNDLE"
