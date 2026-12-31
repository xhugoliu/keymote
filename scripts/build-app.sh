#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

CONFIG="release"
DO_INSTALL=0
DO_LAUNCH=0

for arg in "$@"; do
    case "$arg" in
        debug|release) CONFIG="$arg" ;;
        --install) DO_INSTALL=1 ;;
        --launch) DO_LAUNCH=1 ;;
        *)
            echo "Usage: $0 [debug|release] [--install] [--launch]" >&2
            exit 1
            ;;
    esac
done

APP_DIR="$REPO_ROOT/dist/Keymote.app"
INSTALL_DIR="/Applications/Keymote.app"
DEFAULT_CERT="Keymote Local Dev"
KEYCHAIN="$HOME/Library/Keychains/login.keychain-db"

if [[ -n "${KEYMOTE_CODESIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$KEYMOTE_CODESIGN_IDENTITY"
elif security find-certificate -c "$DEFAULT_CERT" "$KEYCHAIN" >/dev/null 2>&1; then
    SIGN_IDENTITY="$DEFAULT_CERT"
else
    SIGN_IDENTITY="-"
fi

cd "$REPO_ROOT"

echo "==> Running unit tests (swift test --enable-swift-testing --disable-xctest)..."
swift test --enable-swift-testing --disable-xctest

echo "==> Building KeymoteApp ($CONFIG)..."
swift build -c "$CONFIG" --product KeymoteApp
BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN_PATH="$BIN_DIR/KeymoteApp"

echo "==> Assembling $APP_DIR..."
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/Keymote"
chmod +x "$APP_DIR/Contents/MacOS/Keymote"
if [[ -d "$REPO_ROOT/Sources/KeymoteApp/Resources/Icons" ]]; then
    cp -R "$REPO_ROOT/Sources/KeymoteApp/Resources/Icons" "$APP_DIR/Contents/Resources/Icons"
fi
if [[ -d "$REPO_ROOT/Sources/KeymoteCore/Resources/Localization" ]]; then
    cp -R "$REPO_ROOT/Sources/KeymoteCore/Resources/Localization" "$APP_DIR/Contents/Resources/Localization"
fi

mkdir -p "$APP_DIR/Contents/Resources/en.lproj" "$APP_DIR/Contents/Resources/zh-Hans.lproj"
cat > "$APP_DIR/Contents/Resources/en.lproj/InfoPlist.strings" <<'EOF'
"NSBluetoothAlwaysUsageDescription" = "Keymote needs Bluetooth access to stream audio from the Xiaomi RC003 remote microphone over ATVV and read its battery status.";
EOF
cat > "$APP_DIR/Contents/Resources/zh-Hans.lproj/InfoPlist.strings" <<'EOF'
"NSBluetoothAlwaysUsageDescription" = "Keymote 需要蓝牙权限以连接小米遥控器 RC003 的 ATVV 麦克风语音流并读取电量状态。";
EOF

echo "==> Generating AppIcon.icns..."
"$SCRIPT_DIR/build-icon.sh" "$APP_DIR/Contents/Resources/AppIcon.icns"

python3 - "$APP_DIR/Contents/Info.plist" <<'PY'
import plistlib, sys

with open(sys.argv[1], "wb") as f:
    plistlib.dump({
        "CFBundleDevelopmentRegion": "en",
        "CFBundleLocalizations": ["en", "zh-Hans"],
        "CFBundleIdentifier": "com.xhugoliu.keymote",
        "CFBundleName": "Keymote",
        "CFBundleDisplayName": "Keymote",
        "CFBundleExecutable": "Keymote",
        "CFBundleIconFile": "AppIcon",
        "CFBundlePackageType": "APPL",
        "CFBundleVersion": "25",
        "CFBundleShortVersionString": "0.13.1",
        "LSMinimumSystemVersion": "14.0",
        "LSUIElement": True,
        "NSHighResolutionCapable": True,
        "NSPrincipalClass": "NSApplication",
        "NSBluetoothAlwaysUsageDescription": "Keymote needs Bluetooth access to stream audio from the Xiaomi RC003 remote microphone over ATVV and read its battery status.",
    }, f)
PY

echo "==> Signing $APP_DIR (identity: $SIGN_IDENTITY)..."
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_DIR"
else
    codesign --force --deep --sign "$SIGN_IDENTITY" \
        --requirements "=designated => identifier \"com.xhugoliu.keymote\" and certificate leaf[subject.CN] = \"$SIGN_IDENTITY\"" \
        "$APP_DIR"
fi

echo "==> Running packaged self-test..."
"$APP_DIR/Contents/MacOS/Keymote" --self-test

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
