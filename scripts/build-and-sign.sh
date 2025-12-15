#!/bin/bash
set -e

# Configuration
BINARY_NAME="audiocapture"
SIGNING_IDENTITY="${SIGNING_IDENTITY:-AudioCapture Dev}"
ENTITLEMENTS="AudioCapture.entitlements"
BUILD_DIR=".build/release"
OUTPUT_DIR="build"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Building AudioCapture Daemon"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Clean previous build
echo "Cleaning previous build..."
rm -rf "$BUILD_DIR" "$OUTPUT_DIR"

# Build release binary
echo "Building release binary..."
swift build -c release

# Create output directory
echo "Creating output directory..."
mkdir -p "$OUTPUT_DIR"

# Copy binary
echo "Copying binary..."
cp "$BUILD_DIR/$BINARY_NAME" "$OUTPUT_DIR/$BINARY_NAME"

# Check if signing identity exists
echo "Checking for signing identity..."
if ! security find-identity -v -p codesigning | grep -q "$SIGNING_IDENTITY"; then
    echo "⚠️  Warning: Signing identity '$SIGNING_IDENTITY' not found"
    echo "The binary will not be code signed."
    echo ""
    echo "To create a self-signed certificate:"
    echo "1. Open Keychain Access"
    echo "2. Certificate Assistant > Create a Certificate"
    echo "3. Name: AudioCapture Dev"
    echo "4. Identity Type: Self-Signed Root"
    echo "5. Certificate Type: Code Signing"
    echo ""
    echo "Or set SIGNING_IDENTITY environment variable to use a different identity."
    echo ""
    echo "Press Enter to continue without signing, or Ctrl+C to cancel..."
    read
else
    echo "Signing binary with identity: $SIGNING_IDENTITY"
    codesign --force \
             --sign "$SIGNING_IDENTITY" \
             --entitlements "$ENTITLEMENTS" \
             --timestamp \
             --options runtime \
             "$OUTPUT_DIR/$BINARY_NAME"
    
    echo "Verifying signature..."
    codesign -dv --verbose=4 "$OUTPUT_DIR/$BINARY_NAME"
    
    echo "Checking entitlements..."
    codesign -d --entitlements :- "$OUTPUT_DIR/$BINARY_NAME"
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "✅ Build complete!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Binary location: $OUTPUT_DIR/$BINARY_NAME"
echo ""
echo "Next steps:"
echo "1. Run ./scripts/first-run-permissions.sh to grant permissions"
echo "2. Run ./scripts/install.sh to install as LaunchAgent"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
