#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="${1:-$ROOT_DIR/docs/screenshots}"
SDK_PATH="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"

SWIFT_SDK_ARGS=()
if [[ -d "$SDK_PATH" ]]; then
  SWIFT_SDK_ARGS=(-sdk "$SDK_PATH" -target arm64-apple-macosx14.0)
fi

TMP_HOME="$(mktemp -d /tmp/siftify-shot-home.XXXXXX)"
BIN_PATH="$TMP_HOME/make-screenshots"
cleanup() {
  rm -rf "$TMP_HOME"
}
trap cleanup EXIT

mkdir -p "$TMP_HOME/Downloads" "$TMP_HOME/ws/demo-inbox" "$OUT_DIR"
cp "$ROOT_DIR/siftify.config.json" "$TMP_HOME/ws/siftify.config.json"

swift "${SWIFT_SDK_ARGS[@]}" "$ROOT_DIR/swift/MakeDemoSamples.swift" "$TMP_HOME/Downloads"

CORE_SOURCES=(
  "$ROOT_DIR/macos/Sources/SiftifyCore/HardwareRuntimeProfile.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/FileXRayModels.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/ZipArchiveReader.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/FileIconCache.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/DeterministicFormatRouter.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/FileXRayExtractor.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/ModelManager.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/Models.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/ClassifierService.swift"
  "$ROOT_DIR/macos/Sources/SiftifyCore/ScanPipelineCoordinator.swift"
)

FLOW_SOURCES=(
  "$ROOT_DIR/macos/Sources/Siftify/GlassComponents.swift"
  "$ROOT_DIR/macos/Sources/Siftify/FlowStore.swift"
  "$ROOT_DIR/macos/Sources/Siftify/FlowMainView.swift"
  "$ROOT_DIR/macos/Sources/Siftify/FlowInspectorSheet.swift"
  "$ROOT_DIR/macos/Sources/Siftify/FlowCustomizeSheet.swift"
  "$ROOT_DIR/macos/Sources/Siftify/FlowPrivacySheet.swift"
  "$ROOT_DIR/macos/Sources/Siftify/FlowMenuBarView.swift"
)

PRO_SOURCES=(
  "$ROOT_DIR/macos/Sources/SiftifyPro/TidyStore.swift"
  "$ROOT_DIR/macos/Sources/SiftifyPro/SidebarView.swift"
  "$ROOT_DIR/macos/Sources/SiftifyPro/MainCanvasView.swift"
)

swiftc -O -parse-as-library \
  "${SWIFT_SDK_ARGS[@]}" \
  "${CORE_SOURCES[@]}" \
  "${FLOW_SOURCES[@]}" \
  "${PRO_SOURCES[@]}" \
  "$ROOT_DIR/swift/MakeScreenshots.swift" \
  -o "$BIN_PATH"

HOME="$TMP_HOME" \
CFFIXED_USER_HOME="$TMP_HOME" \
LANG="en_US.UTF-8" \
LC_ALL="en_US.UTF-8" \
SIFTIFY_ROOT="$TMP_HOME/ws" \
  "$BIN_PATH" "$OUT_DIR" \
  -AppleLanguages "(en)" \
  -AppleLocale "en_US" \
  -AppleAccentColor 4

ls -lh "$OUT_DIR"
