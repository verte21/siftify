#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Siftify"
APP_BUNDLE="$REPO_ROOT/build/${APP_NAME}.app"
DMG_NAME="Siftify-macOS-arm64.dmg"
DMG_PATH="$REPO_ROOT/build/${DMG_NAME}"
SHA_PATH="${DMG_PATH}.sha256"

if [[ "${1:-}" != "--skip-build" ]]; then
  bash "$REPO_ROOT/scripts/build-app.sh"
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "ERROR: $APP_BUNDLE not found." >&2
  exit 1
fi

echo "==> Auditing $APP_BUNDLE for local build path leaks..."
if strings "$APP_BUNDLE/Contents/MacOS/${APP_NAME}" | grep -qE "/Users/|/opt/homebrew"; then
  echo "ERROR: Found local path string inside $APP_NAME executable!" >&2
  exit 1
fi

for bin in "$APP_BUNDLE/Contents/Resources/engine/"*; do
  if otool -L "$bin" | tail -n +2 | grep -qE "/Users/|/opt/homebrew"; then
    echo "ERROR: Found non-relocated library path in $(basename "$bin")!" >&2
    exit 1
  fi
done

STAGE_DIR="$(mktemp -d)"
cleanup() {
  rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

echo "==> Staging drag-to-Applications disk image..."
ditto "$APP_BUNDLE" "$STAGE_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGE_DIR/Applications"

rm -f "$DMG_PATH" "$SHA_PATH"

echo "==> Compressing $DMG_NAME (UDZO zlib-level=9)..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH" >/dev/null

echo "==> Verifying disk image integrity..."
hdiutil verify "$DMG_PATH" >/dev/null

SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
printf "%s  %s\n" "$SHA256" "$DMG_NAME" > "$SHA_PATH"
DMG_SIZE="$(du -h "$DMG_PATH" | awk '{print $1}')"

echo "==> Built verified macOS installer:"
echo "    DMG:    $DMG_PATH ($DMG_SIZE)"
echo "    SHA256: $SHA256"
