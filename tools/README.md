# Testing Tools

This directory contains tools for testing and validation of the audio capture daemon.

## Tools

### `validate_wav.py`
Python script that validates WAV file format and audio content quality.

**Features:**
- Validates RIFF/WAV file structure
- Checks sample rate, channels, bit depth
- Analyzes audio content (RMS, silence detection, peak levels)
- Outputs JSON reports for automation

**Usage:**
```bash
python3 validate_wav.py --wav /path/to/file.wav --json report.json
```

**Options:**
- `--expect-sr <rate>` - Expected sample rate (default: 48000)
- `--expect-channels <n>` - Expected channel count (default: 2)
- `--min-rms <value>` - Minimum RMS threshold (default: 50)
- `--max-silence-fraction <value>` - Maximum allowed silence (default: 0.98)

### `audiotone/` - Synthetic Audio Test App

**Purpose:** Originally intended to provide a deterministic audio source for automated testing.

**Status:** ⚠️ **Non-functional for automated testing**

**Issue:** ScreenCaptureKit only enumerates applications that are registered with macOS WindowServer as proper GUI applications. The AudioTone app, even when configured as a regular app with audio playback, **does not appear** in ScreenCaptureKit's application list.

**Root Cause:**
- ScreenCaptureKit (`SCShareableContent.excludingDesktopWindows()`) queries WindowServer for running applications
- Apps without visible windows or proper GUI initialization are not included
- Command-line audio tools, even in app bundles, are invisible to ScreenCaptureKit
- This is by design - ScreenCaptureKit is intended for screen recording scenarios

**Verification:**
```bash
# AudioTone is running:
ps aux | grep AudioTone

# But not visible to ScreenCaptureKit:
swift -e 'import ScreenCaptureKit; let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false); print(content.applications.map { $0.applicationName })'
# AudioTone will not appear in the list
```

**Implications:**
- Automated test harness (`scripts/test-harness.sh`) will hang indefinitely
- Manual testing with real GUI apps (Teams, Spotify) is required
- Future enhancement: Build a proper GUI test app with a visible window

**Lesson Learned:** ScreenCaptureKit is designed for capturing from interactive GUI applications, not arbitrary audio-producing processes. This architectural limitation is important for understanding what types of applications can be captured.

## Alternative Testing Approaches

### 1. Manual Testing with Real Apps
Use actual running applications:
```bash
# Test with Spotify
./build/audiocapture --target-bundle-id com.spotify.client --run-for-seconds 30 --output-dir /tmp/test

# Test with Teams
./build/audiocapture --target-bundle-id com.microsoft.teams2 --run-for-seconds 60 --output-dir /tmp/test
```

### 2. Find Running Apps
Discover bundle IDs of running applications:
```bash
# Get bundle ID of any app
osascript -e 'id of app "Spotify"'
osascript -e 'id of app "Microsoft Teams"'

# List all running app bundle IDs visible to ScreenCaptureKit
swift -e 'import ScreenCaptureKit; let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false); for app in content.applications { print("\(app.applicationName): \(app.bundleIdentifier)") }'
```

### 3. Build a Proper GUI Test App
Future enhancement - create a test app with:
- An actual window (even if hidden/minimized)
- Proper NSApplication initialization
- WindowServer registration
- Deterministic audio output

## Summary

The testing infrastructure is functional for manual testing but cannot be fully automated due to ScreenCaptureKit's architectural design. This limitation is inherent to the API and affects any attempt to capture from non-GUI applications.

For production deployments, this is acceptable because:
1. The target application (Microsoft Teams) is a full GUI application
2. The limitation only affects testing, not production usage
3. Manual testing with real applications is more representative of actual use cases
