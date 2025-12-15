# Audio Capture Daemon Spike

A technical spike for capturing Microsoft Teams audio on macOS using ScreenCaptureKit, running as a background LaunchAgent.

## Overview

This project demonstrates a solution for capturing both input and output audio from Microsoft Teams meetings on macOS, regardless of audio device configuration. It uses Swift and native macOS frameworks to solve the critical background operation requirement that caused a previous Python implementation to fail.

**Key Innovation**: Uses ScreenCaptureKit with proper TCC permission handling and LaunchAgent configuration to enable reliable background audio capture.

## Requirements

- macOS 13.0+ (Ventura or later) - Required for ScreenCaptureKit
- Xcode Command Line Tools (for Swift compiler)
- Screen Recording permission (prompted on first run)

## Project Structure

```
.
├── docs/                           # Research and architecture documentation
│   ├── 01-RESEARCH-AUDIO-CAPTURE-METHODS.md
│   ├── 02-RESEARCH-LAUNCHAGENT-VS-LAUNCHDAEMON.md
│   ├── 03-RESEARCH-TCC-PERMISSIONS-CODE-SIGNING.md
│   └── 04-ARCHITECTURE-DESIGN.md
├── Sources/                        # Swift source code
│   ├── main.swift
│   ├── CaptureManager.swift
│   ├── PermissionChecker.swift
│   ├── TeamsDetector.swift
│   ├── StreamHandler.swift
│   └── WAVWriter.swift
├── LaunchAgent/                    # LaunchAgent configuration
│   └── com.audiocapture.daemon.plist
├── scripts/                        # Build and installation scripts
│   ├── build-and-sign.sh
│   ├── first-run-permissions.sh
│   ├── install.sh
│   └── uninstall.sh
├── Package.swift                   # Swift Package Manager configuration
├── AudioCapture.entitlements       # Code signing entitlements
├── Info.plist                      # Bundle information
└── README.md                       # This file
```

## Quick Start

### 1. Build

```bash
./scripts/build-and-sign.sh
```

**Note**: Code signing is recommended but optional for development. If you don't have a signing identity, the script will prompt you to create one or continue unsigned.

### 2. Grant Permissions

```bash
./scripts/first-run-permissions.sh
```

This runs the daemon in foreground to trigger the macOS Screen Recording permission dialog. Grant the permission in System Settings.

### 3. Install as LaunchAgent

```bash
./scripts/install.sh
```

### 4. Start the Daemon

```bash
launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist
```

### 5. Verify It's Running

```bash
# Check if daemon is running
launchctl list | grep audiocapture

# View logs
tail -f ~/Library/Logs/AudioCapture/stderr.log
```

### 6. Test with Teams

1. Start Microsoft Teams
2. Join a meeting
3. Check for WAV files:
   ```bash
   ls -lh ~/Documents/AudioCapture/
   ```

## How It Works

### Architecture Overview

```
┌─────────────────────────────────┐
│    Microsoft Teams              │
│    (Audio Input + Output)       │
└──────────┬──────────────────────┘
           │
           ▼
┌─────────────────────────────────┐
│    ScreenCaptureKit             │
│    (System Audio Capture)       │
└──────────┬──────────────────────┘
           │
           ▼
┌─────────────────────────────────┐
│    AudioCapture Daemon          │
│    (Swift LaunchAgent)          │
│    - Permission checking        │
│    - Teams detection            │
│    - Audio stream management    │
│    - WAV file writing           │
└──────────┬──────────────────────┘
           │
           ▼
┌─────────────────────────────────┐
│    ~/Documents/AudioCapture/    │
│    meeting_YYYY-MM-DD_HH-MM.wav │
└─────────────────────────────────┘
```

### Key Components

1. **PermissionChecker**: Verifies screen recording permission
2. **TeamsDetector**: Locates Teams application
3. **StreamHandler**: Manages ScreenCaptureKit stream
4. **WAVWriter**: Writes audio to WAV files
5. **CaptureManager**: Orchestrates the capture lifecycle

### Why This Succeeds Where Python Failed

| Aspect | Python (Failed) | This Solution (Swift) |
|--------|-----------------|----------------------|
| **Audio API** | PortAudio (legacy) | ScreenCaptureKit (modern) |
| **TCC Handling** | Improper | Native integration |
| **Code Signing** | Script-level | Binary-level |
| **Background Support** | Failed in daemon | Designed for LaunchAgent |
| **Permission Persistence** | ❌ Not stable | ✅ Stable across launches |

## Audio Output

### File Format

- **Format**: WAV (RIFF)
- **Sample Rate**: 48,000 Hz
- **Bit Depth**: 16-bit signed PCM
- **Channels**: 2 (stereo)
- **Location**: `~/Documents/AudioCapture/`
- **Naming**: `meeting_YYYY-MM-DD_HH-MM-SS.wav`

### Example

```bash
$ ls -lh ~/Documents/AudioCapture/
-rw-r--r--  1 user  staff   45M Dec 12 14:30 meeting_2024-12-12_14-30-15.wav

$ afplay ~/Documents/AudioCapture/meeting_2024-12-12_14-30-15.wav
# Plays the captured audio
```

## Configuration

### LaunchAgent Settings

Location: `~/Library/LaunchAgents/com.audiocapture.daemon.plist`

Key settings:
- **RunAtLoad**: Starts on login
- **KeepAlive**: Restarts if crashes
- **ProcessType**: Interactive (for audio access)
- **ThrottleInterval**: 30 seconds between restarts

### Modifying Behavior

Edit `Sources/` files and rebuild:
- Change sample rate in `StreamHandler.swift`
- Modify file naming in `WAVWriter.swift`
- Adjust Teams detection in `TeamsDetector.swift`

## Testing

### Automated Testing Limitation

⚠️ **Important Discovery**: The automated test harness using the synthetic AudioTone app **does not work** due to a ScreenCaptureKit limitation:

**Issue**: ScreenCaptureKit only captures audio from applications that are registered with macOS WindowServer as proper GUI applications. Command-line tools or background apps (even with audio playback) are **not visible** to ScreenCaptureKit.

**Impact**: The test harness script (`./scripts/test-harness.sh`) will hang indefinitely because:
1. AudioTone plays audio but isn't visible to ScreenCaptureKit
2. The capture manager waits for the app to appear (10s retries)
3. The test never completes

**Automated Testing Options**:
1. **Use a real GUI app**: Test with an actual running application (Teams, Spotify, etc.)
2. **Build a proper GUI test app**: Create a test app with an actual window (not currently implemented)
3. **Skip automated testing**: Rely on manual testing with real applications

### Manual Testing (Recommended)

### Manual Testing with Microsoft Teams

```bash
# 1. Build
./scripts/build-and-sign.sh

# 2. Run interactively (foreground)
./build/audiocapture

# 3. Check logs
tail -f ~/Library/Logs/AudioCapture/stderr.log

# 4. Verify WAV files
ls -lh ~/Documents/AudioCapture/
```

### Manual Testing with Other Apps

You can test with any GUI application that plays audio:

```bash
# Example: Spotify
./build/audiocapture --target-bundle-id com.spotify.client --run-for-seconds 30 --output-dir /tmp/test

# Example: Any app by bundle ID
# Find bundle IDs: osascript -e 'id of app "AppName"'
```

### Background Testing (Critical)

```bash
# 1. Install as LaunchAgent
./scripts/install.sh

# 2. Load daemon
launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# 3. Verify running
launchctl list | grep audiocapture

# 4. Start Teams meeting

# 5. Check for audio files
ls -lh ~/Documents/AudioCapture/
```

## Troubleshooting

### Permission Issues

**Problem**: "Screen recording permission denied"

**Solution**:
1. Open System Settings
2. Go to Privacy & Security > Screen Recording
3. Enable checkbox for AudioCapture
4. Restart daemon:
   ```bash
   launchctl unload ~/Library/LaunchAgents/com.audiocapture.daemon.plist
   launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist
   ```

### Teams Not Detected

**Problem**: "Teams application not found"

**Solution**:
- Ensure Teams is running
- Check logs for Teams bundle ID:
  ```bash
  tail -f ~/Library/Logs/AudioCapture/stderr.log
  ```
- If Teams bundle ID changed, update `TeamsDetector.swift`

### No Audio Captured

**Problem**: WAV files created but empty or silent

**Solution**:
1. Verify screen recording permission granted
2. Check Teams is actually playing audio
3. Ensure daemon running via launchctl (not manually)
4. Review logs for errors:
   ```bash
   tail -100 ~/Library/Logs/AudioCapture/stderr.log
   ```

### Daemon Won't Start

**Problem**: LaunchAgent not loading

**Solution**:
```bash
# Check plist validity
plutil -lint ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# Check launchd logs
log show --predicate 'subsystem == "com.apple.launchd"' --last 10m | grep audiocapture

# Verify binary exists and is executable
ls -l ~/Library/Application\ Support/AudioCapture/audiocapture

# Check code signature
codesign -dv ~/Library/Application\ Support/AudioCapture/audiocapture
```

## Uninstallation

```bash
./scripts/uninstall.sh
```

This will:
1. Unload the LaunchAgent
2. Remove the binary
3. Optionally remove logs
4. Optionally remove captured audio files

**Note**: TCC permissions must be manually revoked in System Settings or via:
```bash
tccutil reset ScreenCapture com.audiocapture.daemon
```

## Documentation

Comprehensive research and design documentation is available in `docs/`:

1. **[Audio Capture Methods](docs/01-RESEARCH-AUDIO-CAPTURE-METHODS.md)**: Analysis of different approaches including ScreenCaptureKit, AVAudioEngine, BlackHole, etc.

2. **[LaunchAgent vs LaunchDaemon](docs/02-RESEARCH-LAUNCHAGENT-VS-LAUNCHDAEMON.md)**: Critical distinction explaining why LaunchAgent is required for audio access.

3. **[TCC Permissions & Code Signing](docs/03-RESEARCH-TCC-PERMISSIONS-CODE-SIGNING.md)**: Detailed guide on permissions, entitlements, and code signing requirements.

4. **[Architecture Design](docs/04-ARCHITECTURE-DESIGN.md)**: Complete system architecture, data flows, and implementation details.

## Known Limitations

1. **macOS 13+ Required**: ScreenCaptureKit only available on Ventura and later
2. **GUI Applications Only**: ScreenCaptureKit only captures from applications with WindowServer registration (proper GUI apps with windows). Command-line tools and background-only apps cannot be captured, even if they produce audio
3. **Teams Detection**: Relies on bundle identifier (may break with Teams updates)
4. **Screen Recording Permission**: May seem invasive to users
5. **No Speaker Separation**: Cannot distinguish individual speakers in multi-party calls
6. **Audio Only**: No video or screen capture
7. **Automated Testing**: Cannot be fully automated due to limitation #2 - requires manual testing with real GUI applications

## Future Improvements

- **Phase 2**: Enhanced Teams detection, audio quality monitoring, cloud upload
- **Phase 3**: Encryption at rest, notarization, user consent flow, legal compliance

## Legal & Privacy Notice

⚠️ **IMPORTANT**: This tool captures ALL audio from Teams meetings, including other participants.

**Legal Requirements**:
- May require consent from all parties (check local laws)
- Consider implementing notification mechanisms
- Document data retention policies
- Ensure compliance with recording laws in your jurisdiction

**Privacy Considerations**:
- Audio files stored unencrypted
- User has full control over captured files
- No audio transmitted externally

## Contributing

This is a technical spike for research and proof-of-concept. For production use:
- Implement encryption at rest
- Add user consent mechanisms
- Implement audio quality analysis
- Add configuration file support
- Consider notarization for distribution

## License

This is a research project. Check with legal before using in production.

## References

- [ScreenCaptureKit Documentation](https://developer.apple.com/documentation/screencapturekit)
- [LaunchAgent/LaunchDaemon Guide](https://developer.apple.com/library/archive/documentation/MacOSX/Conceptual/BPSystemStartup/Chapters/CreatingLaunchdJobs.html)
- [TCC Database Overview](https://developer.apple.com/documentation/bundleresources/information_property_list/protected_resources)

---

**Project Status**: ✅ Technical Spike Complete

This implementation successfully addresses the Python failure by using native macOS frameworks with proper background operation support.
