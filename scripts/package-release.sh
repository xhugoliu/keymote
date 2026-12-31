#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${APP_BUNDLE:-$ROOT_DIR/dist/Keymote.app}"
DRIVER_BUNDLE="${DRIVER_BUNDLE:-$ROOT_DIR/dist/KeymoteMic.driver}"
OUT_DIR="${OUT_DIR:-$ROOT_DIR/dist/release}"

if [[ ! -d "$APP_BUNDLE" ]]; then
    echo "Error: app bundle not found at $APP_BUNDLE (run ./scripts/build-app.sh first)" >&2
    exit 1
fi

VERSION="${KEYMOTE_VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_BUNDLE/Contents/Info.plist")}"
VERSION="${VERSION#v}"
TAG="${RELEASE_TAG:-v${VERSION}}"

if [[ -n "${ARCH_LABEL:-}" ]]; then
    RESOLVED_ARCH="$ARCH_LABEL"
else
    ARCHS_RAW="$(lipo -archs "$APP_BUNDLE/Contents/MacOS/Keymote")"
    if [[ "$ARCHS_RAW" == *"arm64"* && "$ARCHS_RAW" == *"x86_64"* ]]; then
        RESOLVED_ARCH="universal"
    else
        RESOLVED_ARCH="$(echo "$ARCHS_RAW" | tr ' ' '-')"
    fi
fi

ZIP_NAME="Keymote-${TAG}-${RESOLVED_ARCH}.zip"
DMG_NAME="Keymote-${TAG}-${RESOLVED_ARCH}.dmg"
DRIVER_ZIP_NAME="KeymoteMic-${TAG}-${RESOLVED_ARCH}.zip"
ZIP_PATH="$OUT_DIR/$ZIP_NAME"
DMG_PATH="$OUT_DIR/$DMG_NAME"
DRIVER_ZIP_PATH="$OUT_DIR/$DRIVER_ZIP_NAME"
CHECKSUM_PATH="$OUT_DIR/SHA256SUMS.txt"
LATEST_JSON_PATH="$OUT_DIR/latest.json"
REPO_SLUG="${RELEASE_REPO:-xhugoliu/keymote}"
IS_NOTARIZED="${NOTARIZED:-false}"

mkdir -p "$OUT_DIR"
rm -f "$ZIP_PATH" "$DMG_PATH" "$DRIVER_ZIP_PATH" "$CHECKSUM_PATH" "$LATEST_JSON_PATH"

echo "==> Creating ZIP archive ($ZIP_NAME)..."
ditto -c -k --keepParent "$APP_BUNDLE" "$ZIP_PATH"

echo "==> Creating DMG image ($DMG_NAME)..."
STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/keymote-dmg.XXXXXX")"
trap 'rm -rf "$STAGE_DIR"' EXIT

ditto "$APP_BUNDLE" "$STAGE_DIR/Keymote.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
    -volname "Keymote ${VERSION}" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    -imagekey zlib-level=9 \
    "$DMG_PATH"

# Optional Developer ID signing + Apple notarization for the DMG when configured.
if [[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" == "Developer ID Application:"* ]]; then
    echo "==> Signing DMG with \"$CODESIGN_IDENTITY\"..."
    DMG_SIGN_ARGS=(--force --sign "$CODESIGN_IDENTITY" --timestamp)
    if [[ -n "${CODESIGN_KEYCHAIN:-}" ]]; then
        DMG_SIGN_ARGS+=(--keychain "$CODESIGN_KEYCHAIN")
    fi
    codesign "${DMG_SIGN_ARGS[@]}" "$DMG_PATH"

    if [[ -n "${NOTARY_KEYCHAIN_PROFILE:-}" ]]; then
        echo "==> Notarizing DMG via notarytool profile \"$NOTARY_KEYCHAIN_PROFILE\"..."
        NOTARY_ARGS=(submit "$DMG_PATH" --keychain-profile "$NOTARY_KEYCHAIN_PROFILE" --wait)
        if [[ -n "${CODESIGN_KEYCHAIN:-}" ]]; then
            NOTARY_ARGS+=(--keychain "$CODESIGN_KEYCHAIN")
        fi
        xcrun notarytool "${NOTARY_ARGS[@]}"
        xcrun stapler staple "$DMG_PATH"
        xcrun stapler validate "$DMG_PATH"
    fi
fi

# Package optional standalone KeymoteMic.driver archive alongside install/uninstall helpers.
DRIVER_STAGE="$STAGE_DIR/KeymoteMic-${TAG}"
mkdir -p "$DRIVER_STAGE"
if [[ -d "$DRIVER_BUNDLE" ]]; then
    ditto "$DRIVER_BUNDLE" "$DRIVER_STAGE/KeymoteMic.driver"
elif [[ -d "$APP_BUNDLE/Contents/Resources/Drivers/KeymoteMic.driver" ]]; then
    ditto "$APP_BUNDLE/Contents/Resources/Drivers/KeymoteMic.driver" "$DRIVER_STAGE/KeymoteMic.driver"
else
    echo "Error: KeymoteMic.driver not found for standalone archive" >&2
    exit 1
fi
cp "$ROOT_DIR/scripts/install-mic-driver.sh" "$DRIVER_STAGE/install-mic-driver.sh"
cp "$ROOT_DIR/scripts/uninstall-mic-driver.sh" "$DRIVER_STAGE/uninstall-mic-driver.sh"
cp "$ROOT_DIR/LICENSE" "$DRIVER_STAGE/LICENSE"
chmod +x "$DRIVER_STAGE/install-mic-driver.sh" "$DRIVER_STAGE/uninstall-mic-driver.sh"

echo "==> Creating optional virtual mic driver archive ($DRIVER_ZIP_NAME)..."
ditto -c -k --keepParent "$DRIVER_STAGE" "$DRIVER_ZIP_PATH"

echo "==> Writing SHA256SUMS.txt..."
(
    cd "$OUT_DIR"
    shasum -a 256 "$ZIP_NAME" "$DMG_NAME" "$DRIVER_ZIP_NAME" > SHA256SUMS.txt
)

ZIP_SHA256="$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')"
DMG_SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
DRIVER_ZIP_SHA256="$(shasum -a 256 "$DRIVER_ZIP_PATH" | awk '{print $1}')"

echo "==> Writing in-app update manifest (latest.json)..."
python3 - "$LATEST_JSON_PATH" "$VERSION" "$TAG" "$REPO_SLUG" "$RESOLVED_ARCH" "$ZIP_NAME" "$ZIP_SHA256" "$IS_NOTARIZED" <<'PY'
import datetime, json, sys

out_path, version, tag, repo, arch, zip_name, zip_sha, notarized_str = sys.argv[1:9]
platform_key = f"macos-{arch}"
payload = {
    "version": version,
    "tag": tag,
    "publishedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
    "releaseURL": f"https://github.com/{repo}/releases/tag/{tag}",
    "minimumMacOS": "14.0",
    "notarized": notarized_str.lower() == "true",
    "platforms": {
        platform_key: {
            "url": f"https://github.com/{repo}/releases/download/{tag}/{zip_name}",
            "sha256": zip_sha,
        }
    },
}
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")
PY

if [[ "${WRITE_GITHUB_OUTPUT:-0}" == "1" && -n "${GITHUB_OUTPUT:-}" ]]; then
    {
        echo "version=$VERSION"
        echo "tag=$TAG"
        echo "arch_label=$RESOLVED_ARCH"
        echo "zip_name=$ZIP_NAME"
        echo "zip_path=$ZIP_PATH"
        echo "zip_sha256=$ZIP_SHA256"
        echo "dmg_name=$DMG_NAME"
        echo "dmg_path=$DMG_PATH"
        echo "dmg_sha256=$DMG_SHA256"
        echo "driver_zip_name=$DRIVER_ZIP_NAME"
        echo "driver_zip_path=$DRIVER_ZIP_PATH"
        echo "driver_zip_sha256=$DRIVER_ZIP_SHA256"
        echo "checksum_path=$CHECKSUM_PATH"
        echo "latest_json_path=$LATEST_JSON_PATH"
    } >> "$GITHUB_OUTPUT"
fi

echo "==> Release artifacts ready in $OUT_DIR:"
ls -lh "$ZIP_PATH" "$DMG_PATH" "$DRIVER_ZIP_PATH" "$CHECKSUM_PATH" "$LATEST_JSON_PATH"
cat "$CHECKSUM_PATH"
