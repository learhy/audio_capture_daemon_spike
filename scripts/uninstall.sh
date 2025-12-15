#!/bin/bash

# Configuration
BINARY_NAME="audiocapture"
BUNDLE_ID="com.audiocapture.daemon"
INSTALL_DIR="$HOME/Library/Application Support/AudioCapture"
LOG_DIR="$HOME/Library/Logs/AudioCapture"
LAUNCHAGENT_PLIST="$HOME/Library/LaunchAgents/$BUNDLE_ID.plist"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Uninstalling AudioCapture Daemon"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Unload LaunchAgent
if launchctl list | grep -q "$BUNDLE_ID"; then
    echo "Unloading LaunchAgent..."
    launchctl unload "$LAUNCHAGENT_PLIST" 2>/dev/null || true
else
    echo "LaunchAgent not currently loaded"
fi

# Remove LaunchAgent plist
if [ -f "$LAUNCHAGENT_PLIST" ]; then
    echo "Removing LaunchAgent plist..."
    rm "$LAUNCHAGENT_PLIST"
fi

# Remove binary
if [ -d "$INSTALL_DIR" ]; then
    echo "Removing binary from $INSTALL_DIR..."
    rm -rf "$INSTALL_DIR"
fi

# Ask about logs
echo ""
read -p "Remove logs from $LOG_DIR? (y/N): " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    rm -rf "$LOG_DIR"
    echo "Logs removed"
fi

# Ask about captured audio files
AUDIO_DIR="$HOME/Documents/AudioCapture"
if [ -d "$AUDIO_DIR" ]; then
    echo ""
    read -p "Remove captured audio files from $AUDIO_DIR? (y/N): " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        rm -rf "$AUDIO_DIR"
        echo "Audio files removed"
    fi
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "✅ Uninstallation complete!"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "Note: TCC permissions are not automatically removed."
echo "To remove permissions:"
echo "  tccutil reset ScreenCapture $BUNDLE_ID"
echo "  tccutil reset Microphone $BUNDLE_ID"
echo ""
echo "Or manually in System Settings:"
echo "  Privacy & Security > Screen Recording"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
