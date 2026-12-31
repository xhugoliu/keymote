#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CONFIG="release"
DO_INSTALL=0
DO_LAUNCH=0
SKIP_TESTS=0

for arg in "$@"; do
    case "$arg" in
        debug|release) CONFIG="$arg" ;;
        --install) DO_INSTALL=1 ;;
        --launch) DO_LAUNCH=1 ;;
        --skip-tests) SKIP_TESTS=1 ;;
        *)
            echo "Usage: $0 [debug|release] [--skip-tests] [--install] [--launch]" >&2
            exit 1
            ;;
    esac
done

APP_DIR="$REPO_ROOT/dist/Keymote.app"
DRIVER_DIST="$REPO_ROOT/dist/KeymoteMic.driver"
INSTALL_DIR="/Applications/Keymote.app"
DEFAULT_CERT="Keymote Local Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

DEFAULT_VERSION="$(sed -nE 's/^[[:space:]]*public static let current = "([^"]+)"/\1/p' "$REPO_ROOT/Sources/KeymoteCore/Model/KeymoteVersion.swift" | head -n 1)"
if [[ -z "$DEFAULT_VERSION" ]]; then
    echo "Error: failed to read KeymoteVersion.current from Sources/KeymoteCore/Model/KeymoteVersion.swift" >&2
    exit 1
fi

VERSION="${KEYMOTE_VERSION:-$DEFAULT_VERSION}"
VERSION="${VERSION#v}"
BUILD_NUMBER="${KEYMOTE_BUILD_NUMBER:-31}"
BUILD_ARCHS="${BUILD_ARCHS:-arm64}"

SIGN_IDENTITY="${CODESIGN_IDENTITY:-${KEYMOTE_CODESIGN_IDENTITY:-}}"
if [[ -z "$SIGN_IDENTITY" ]]; then
    if security find-identity -p codesigning "$KEYCHAIN" 2>/dev/null | grep -Fq "\"$DEFAULT_CERT\""; then
        SIGN_IDENTITY="$DEFAULT_CERT"
    else
        SIGN_IDENTITY="-"
    fi
fi

ENABLE_HARDENED_RUNTIME="${CODESIGN_HARDENED_RUNTIME:-0}"
if [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]]; then
    ENABLE_HARDENED_RUNTIME="1"
fi

cd "$REPO_ROOT"

if [[ "$SKIP_TESTS" -eq 0 ]]; then
    echo "==> Running unit tests (swift test --enable-swift-testing --disable-xctest)..."
    TEST_CMD=(swift test --enable-swift-testing --disable-xctest)
    if [[ "${SWIFT_WARNINGS_AS_ERRORS:-0}" == "1" ]]; then
        TEST_CMD+=(-Xswiftc -warnings-as-errors)
    fi
    "${TEST_CMD[@]}"
fi

BUILD_CMD=(swift build -c "$CONFIG" --product KeymoteApp)
BIN_PATH_CMD=(swift build -c "$CONFIG")
read -r -a ARCH_ARRAY <<< "$BUILD_ARCHS"
for arch in "${ARCH_ARRAY[@]}"; do
    if [[ -n "$arch" ]]; then
        BUILD_CMD+=(--arch "$arch")
        BIN_PATH_CMD+=(--arch "$arch")
    fi
done
BIN_PATH_CMD+=(--show-bin-path)
if [[ "${SWIFT_WARNINGS_AS_ERRORS:-0}" == "1" ]]; then
    BUILD_CMD+=(-Xswiftc -warnings-as-errors)
fi

echo "==> Building KeymoteApp ($CONFIG, version=${VERSION}, build=${BUILD_NUMBER}, archs=${BUILD_ARCHS})..."
"${BUILD_CMD[@]}"
BIN_DIR="$("${BIN_PATH_CMD[@]}")"
BIN_PATH="$BIN_DIR/KeymoteApp"

if [[ ! -x "$BIN_PATH" ]]; then
    echo "Error: expected KeymoteApp binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "==> Building optional KeymoteMic.driver..."
BUILD_ARCHS="$BUILD_ARCHS" CODESIGN_IDENTITY="$SIGN_IDENTITY" "$SCRIPT_DIR/build-mic-driver.sh" "$DRIVER_DIST"

echo "==> Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources/Drivers"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/Keymote"
chmod +x "$APP_DIR/Contents/MacOS/Keymote"
cp "$REPO_ROOT/LICENSE" "$APP_DIR/Contents/Resources/LICENSE"

if [[ -d "$REPO_ROOT/Sources/KeymoteApp/Resources/Icons" ]]; then
    cp -R "$REPO_ROOT/Sources/KeymoteApp/Resources/Icons" "$APP_DIR/Contents/Resources/Icons"
fi
if [[ -d "$REPO_ROOT/Sources/KeymoteCore/Resources/Localization" ]]; then
    cp -R "$REPO_ROOT/Sources/KeymoteCore/Resources/Localization" "$APP_DIR/Contents/Resources/Localization"
fi

# Bundle pre-built MIT KeymoteMic.driver & install/uninstall helpers so Homebrew/DMG users
# can install Remote Mic with zero compiler or source checkout requirements.
ditto "$DRIVER_DIST" "$APP_DIR/Contents/Resources/Drivers/KeymoteMic.driver"
cp "$SCRIPT_DIR/install-mic-driver.sh" "$APP_DIR/Contents/Resources/Drivers/install-mic-driver.sh"
cp "$SCRIPT_DIR/uninstall-mic-driver.sh" "$APP_DIR/Contents/Resources/Drivers/uninstall-mic-driver.sh"
chmod +x "$APP_DIR/Contents/Resources/Drivers/install-mic-driver.sh" \
         "$APP_DIR/Contents/Resources/Drivers/uninstall-mic-driver.sh"

mkdir -p "$APP_DIR/Contents/Resources/en.lproj" "$APP_DIR/Contents/Resources/zh-Hans.lproj"
cat > "$APP_DIR/Contents/Resources/en.lproj/InfoPlist.strings" <<'EOF'
"NSBluetoothAlwaysUsageDescription" = "Keymote needs Bluetooth access to stream audio from the Xiaomi RC003 remote microphone over ATVV and read its battery status.";
EOF
cat > "$APP_DIR/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'EOF'
"NSBluetoothAlwaysUsageDescription" = "Keymote 需要蓝牙权限以连接小米遥控器 RC003 的 ATVV 麦克风语音流并读取电量状态。";
EOF

echo "==> Generating AppIcon.icns..."
"$SCRIPT_DIR/build-icon.sh" "$APP_DIR/Contents/Resources/AppIcon.icns"

python3 - "$APP_DIR/Contents/Info.plist" "$VERSION" "$BUILD_NUMBER" <<'PY'
import plistlib, sys

plist_path, version, build_num = sys.argv[1], sys.argv[2], sys.argv[3]
with open(plist_path, "wb") as f:
    plistlib.dump({
        "CFBundleDevelopmentRegion": "en",
        "CFBundleLocalizations": ["en", "zh-Hans"],
        "CFBundleIdentifier": "com.xhugoliu.keymote",
        "CFBundleName": "Keymote",
        "CFBundleDisplayName": "Keymote",
        "CFBundleExecutable": "Keymote",
        "CFBundleIconFile": "AppIcon",
        "CFBundlePackageType": "APPL",
        "CFBundleVersion": str(build_num),
        "CFBundleShortVersionString": str(version),
        "LSMinimumSystemVersion": "14.0",
        "LSUIElement": True,
        "NSHighResolutionCapable": True,
        "NSPrincipalClass": "NSApplication",
        "NSBluetoothAlwaysUsageDescription": "Keymote needs Bluetooth access to stream audio from the Xiaomi RC003 remote microphone over ATVV and read its battery status.",
    }, f)
PY

sign_bundle() {
    local target="$1"
    local is_app="$2"
    local args=(--force --sign "$SIGN_IDENTITY")
    if [[ -n "${CODESIGN_KEYCHAIN:-}" ]]; then
        args+=(--keychain "$CODESIGN_KEYCHAIN")
    fi
    if [[ "$is_app" == "1" ]]; then
        if [[ -n "${CODESIGN_LEAF_SHA1:-}" ]]; then
            local leaf_sha1
            leaf_sha1="$(printf '%s' "$CODESIGN_LEAF_SHA1" | tr '[:upper:]' '[:lower:]')"
            args+=(--requirements "=designated => identifier \"com.xhugoliu.keymote\" and certificate leaf = H\"${leaf_sha1}\"")
        elif [[ "$SIGN_IDENTITY" == "$DEFAULT_CERT" ]]; then
            args+=(--requirements "=designated => identifier \"com.xhugoliu.keymote\" and certificate leaf[subject.CN] = \"$SIGN_IDENTITY\"")
        fi
    fi
    if [[ "$ENABLE_HARDENED_RUNTIME" == "1" ]]; then
        if [[ "$is_app" == "1" ]]; then
            args+=(--options runtime --timestamp)
        else
            args+=(--timestamp)
        fi
    fi
    codesign "${args[@]}" "$target"
}

echo "==> Signing $APP_DIR inside-out (identity: $SIGN_IDENTITY, hardened_runtime=${ENABLE_HARDENED_RUNTIME})..."
sign_bundle "$APP_DIR/Contents/Resources/Drivers/KeymoteMic.driver" 0
sign_bundle "$APP_DIR" 1
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

echo "==> Running packaged self-test..."
"$APP_DIR/Contents/MacOS/Keymote" --self-test
"$APP_DIR/Contents/MacOS/Keymote" --version

if [[ "$DO_INSTALL" -eq 1 ]]; then
    echo "==> Stopping running Keymote instances..."
    pkill -TERM -f "Keymote.app/Contents/MacOS/Keymote" 2>/dev/null || true
    sleep 0.4

    echo "==> Installing to $INSTALL_DIR..."
    rm -rf "$INSTALL_DIR"
    ditto "$APP_DIR" "$INSTALL_DIR"
    codesign --verify --deep --strict "$INSTALL_DIR"
    echo "==> Installed: $INSTALL_DIR"
fi

if [[ "$DO_LAUNCH" -eq 1 ]]; then
    TARGET_APP="$APP_DIR"
    if [[ "$DO_INSTALL" -eq 1 ]]; then
        TARGET_APP="$INSTALL_DIR"
    fi
    echo "==> Launching $TARGET_APP..."
    open "$TARGET_APP"
fi

echo "==> Done."
