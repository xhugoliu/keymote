#!/usr/bin/env bash
set -euo pipefail

# Programmatically renders all 12 bilingual README showcase assets (3 static + 3 animated WebP × ZH/EN)
# by driving the real KeymoteCore engines and real KeymoteApp SwiftUI views offscreen.
#
# Usage:
#   ./scripts/generate-showcase.sh
#   ./scripts/generate-showcase.sh --skip-build --lang zh-Hans --only grid-pointer
#   ./scripts/generate-showcase.sh --dump-samples /tmp/keymote-showcase-samples

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_BIN="$REPO_ROOT/dist/Keymote.app/Contents/MacOS/Keymote"

SKIP_BUILD=0
PASS_ARGS=()

for arg in "$@"; do
    if [[ "$arg" == "--skip-build" ]]; then
        SKIP_BUILD=1
    else
        PASS_ARGS+=("$arg")
    fi
done

cd "$REPO_ROOT"

if [[ "$SKIP_BUILD" -eq 0 || ! -x "$APP_BIN" ]]; then
    echo "==> Building packaged Keymote.app (release) for showcase rendering..."
    "$SCRIPT_DIR/build-app.sh" release
fi

echo "==> Rendering bilingual showcase assets into docs/assets/..."
exec "$APP_BIN" --render-showcase --out "$REPO_ROOT/docs/assets" "${PASS_ARGS[@]}"
