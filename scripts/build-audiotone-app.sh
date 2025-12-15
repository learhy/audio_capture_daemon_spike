#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC_DIR="$ROOT_DIR/tools/audiotone"
OUT_DIR="$ROOT_DIR/build/AudioTone.app"
MACOS_DIR="$OUT_DIR/Contents/MacOS"

BIN_NAME="AudioTone"
BUNDLE_ID="com.audiocapture.audiotone"
SIGNING_IDENTITY="${SIGNING_IDENTITY:-AudioCapture Dev}"

rm -rf "$OUT_DIR"
mkdir -p "$MACOS_DIR"
mkdir -p "$OUT_DIR/Contents"

cp "$SRC_DIR/Info.plist" "$OUT_DIR/Contents/Info.plist"

# Build the app binary
swiftc -O \
  -o "$MACOS_DIR/$BIN_NAME" \
  "$SRC_DIR/AudioTone.swift" \
  -framework AppKit \
  -framework AVFoundation

chmod 755 "$MACOS_DIR/$BIN_NAME"

# Optional signing (best-effort)
if security find-identity -v -p codesigning | grep -q "$SIGNING_IDENTITY"; then
  echo "Signing AudioTone.app with identity: $SIGNING_IDENTITY"
  codesign --force --sign "$SIGNING_IDENTITY" --timestamp --options runtime "$OUT_DIR"
else
  echo "Warning: signing identity '$SIGNING_IDENTITY' not found; leaving AudioTone.app unsigned" >&2
fi

# Sanity check bundle id
/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$OUT_DIR/Contents/Info.plist" >/dev/null || true

echo "Built: $OUT_DIR"
echo "Bundle ID: $BUNDLE_ID"