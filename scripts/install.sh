#!/bin/bash
set -e

# Configuration
BINARY_NAME="audiocapture"
BUNDLE_ID="com.audiocapture.daemon"
SOURCE_BINARY="build/$BINARY_NAME"
INSTALL_DIR="$HOME/Library/Application Support/AudioCapture"
LOG_DIR="$HOME/Library/Logs/AudioCapture"
LAUNCHAGENT_DIR="$HOME/Library/LaunchAgents"
LAUNCHAGENT_PLIST="$LAUNCHAGENT_DIR/$BUNDLE_ID.plist"
TEMPLATE_PLIST="LaunchAgent/$BUNDLE_ID.plist"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Installing AudioCapture Daemon"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Check if binary exists
if [ ! -f "$SOURCE_BINARY" ]; then
    echo "❌ Error: Binary not found at $SOURCE_BINARY"
    echo "Please run ./scripts/build-and-sign.sh first"
    exit 1
fi

# Unload existing LaunchAgent if running
if launchctl list | grep -q "$BUNDLE_ID"; then
    echo "Unloading existing LaunchAgent..."
    launchctl unload "$LAUNCHAGENT_PLIST" 2>/dev/null || true
fi

# Create directories
echo "Creating directories..."
mkdir -p "$INSTALL_DIR"
mkdir -p "$LOG_DIR"
mkdir -p "$LAUNCHAGENT_DIR"

# Copy binary
echo "Installing binary to $INSTALL_DIR..."
cp "$SOURCE_BINARY" "$INSTALL_DIR/$BINARY_NAME"
chmod 755 "$INSTALL_DIR/$BINARY_NAME"

# Create LaunchAgent plist with actual paths
echo "Creating LaunchAgent plist..."
sed -e "s|BINARY_PATH_PLACEHOLDER|$INSTALL_DIR/$BINARY_NAME|g" \
    -e "s|LOG_DIR_PLACEHOLDER|$LOG_DIR|g" \
    -e "s|WORKING_DIR_PLACEHOLDER|$INSTALL_DIR|g" \
    "$TEMPLATE_PLIST" > "$LAUNCHAGENT_PLIST"

chmod 644 "$LAUNCHAGENT_PLIST"

# Validate plist
echo "Validating plist..."
plutil -lint "$LAUNCHAGENT_PLIST"

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "✅ Installation complete!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "Installation locations:"
echo "  Binary:      $INSTALL_DIR/$BINARY_NAME"
echo "  LaunchAgent: $LAUNCHAGENT_PLIST"
echo "  Logs:        $LOG_DIR"
echo "  Audio files: $HOME/Documents/AudioCapture"
echo ""
echo "To start the daemon:"
echo "  launchctl load $LAUNCHAGENT_PLIST"
echo ""
echo "To check if running:"
echo "  launchctl list | grep $BUNDLE_ID"
echo ""
echo "To view logs:"
echo "  tail -f $LOG_DIR/stderr.log"
echo ""
echo "To uninstall:"
echo "  ./scripts/uninstall.sh"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
