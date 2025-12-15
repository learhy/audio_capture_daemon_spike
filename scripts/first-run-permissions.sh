#!/bin/bash
set -e

BINARY="build/audiocapture"

echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "AudioCapture Permission Setup"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"

# Check if binary exists
if [ ! -f "$BINARY" ]; then
    echo "❌ Error: Binary not found at $BINARY"
    echo "Please run ./scripts/build-and-sign.sh first"
    exit 1
fi

echo "This script will run the AudioCapture daemon in foreground mode"
echo "to trigger the macOS permission dialog for screen recording."
echo ""
echo "⚠️  IMPORTANT:"
echo "- A permission dialog will appear"
echo "- Click 'Allow' or 'Open System Settings'"
echo "- If System Settings opens, enable AudioCapture in Screen Recording"
echo "- The daemon will check permissions and exit"
echo ""
echo "Press Enter to continue..."
read

echo ""
echo "Starting AudioCapture daemon..."
echo "Watching for permission prompt..."
echo ""

# Run the binary
"$BINARY" &
PID=$!

# Wait a few seconds for permission check
sleep 5

# Check if still running
if kill -0 $PID 2>/dev/null; then
    echo ""
    echo "Daemon is running. Stopping it..."
    kill -TERM $PID
    wait $PID 2>/dev/null || true
fi

echo ""
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo "Permission check complete"
echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
echo ""
echo "To verify permissions were granted:"
echo "1. Open System Settings"
echo "2. Go to Privacy & Security > Screen Recording"
echo "3. Check if AudioCapture is listed and enabled"
echo ""
echo "If permissions were granted, you can now install:"
echo "  ./scripts/install.sh"
echo ""
