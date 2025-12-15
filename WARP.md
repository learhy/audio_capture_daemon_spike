# WARP.md

This file provides guidance to WARP (warp.dev) when working with code in this repository.

## What this repo is
A Swift (SwiftPM) executable that captures Microsoft Teams meeting audio on macOS via ScreenCaptureKit, intended to run persistently as a per-user `launchd` **LaunchAgent**.

## Common commands
### Build
Preferred (builds release binary to `build/audiocapture` and optionally code-signs with entitlements):
```bash
./scripts/build-and-sign.sh
```

SwiftPM directly:
```bash
swift build
swift build -c release
```

### Run locally (foreground)
```bash
./build/audiocapture
```

### Trigger Screen Recording permission (first run)
Runs the daemon briefly in the foreground to trigger the TCC prompt:
```bash
./scripts/first-run-permissions.sh
```

### Install / uninstall LaunchAgent
Install (copies binary + writes per-user LaunchAgent plist):
```bash
./scripts/install.sh
```

Uninstall:
```bash
./scripts/uninstall.sh
```

### Control the LaunchAgent
After install, the plist lives at:
`~/Library/LaunchAgents/com.audiocapture.daemon.plist`

Load / unload:
```bash
launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist
launchctl unload ~/Library/LaunchAgents/com.audiocapture.daemon.plist
```

Check if it’s running:
```bash
launchctl list | grep com.audiocapture.daemon
```

### Logs
The LaunchAgent redirects stdout/stderr to:
`~/Library/Logs/AudioCapture/stdout.log`
`~/Library/Logs/AudioCapture/stderr.log`

Tail logs:
```bash
tail -f ~/Library/Logs/AudioCapture/stderr.log
```

### Captured audio output
WAV files are written under:
`~/Documents/AudioCapture/meeting_<yyyy-MM-dd_HH-mm-ss>.wav`

### Tests
There is a SwiftPM test target (`AudioCaptureTests`), but currently no test files under `Tests/`.

Run tests:
```bash
swift test
```

Run a single test (once tests exist):
```bash
swift test --filter <pattern>
# example:
# swift test --filter AudioCaptureTests.testWAVWriterCreatesFile
```

### Reset permissions (TCC)
If you need to re-trigger prompts:
```bash
tccutil reset ScreenCapture com.audiocapture.daemon
# (Microphone is not currently requested by this spike, but uninstall.sh prints it as an option)
```

## Code architecture (big picture)
### SwiftPM target layout
- `Package.swift`: defines one executable product `audiocapture` (macOS 13+).
- `Sources/`: implementation.
- `LaunchAgent/`: LaunchAgent plist template with placeholders.
- `scripts/`: build/sign/install helper scripts.
- `docs/`: research + architecture notes (start with `docs/04-ARCHITECTURE-DESIGN.md`).

### Runtime flow
Entry point is `Sources/AudioCaptureDaemonMain.swift`:
- Sets up SIGTERM/SIGINT handlers.
- Creates `CaptureManager` and runs an async loop.

`CaptureManager` is the orchestrator (`Sources/CaptureManager.swift`):
1. **Permission gating** via `PermissionChecker.ensurePermissions()`.
   - Uses `SCShareableContent.excludingDesktopWindows(...)` to validate Screen Recording permission.
2. **Teams detection** via `TeamsDetector.findTeamsApplication()`.
   - Tries known Teams bundle IDs first, then falls back to matching app name.
3. **Capture** via `StreamHandler`.
   - Starts a ScreenCaptureKit `SCStream` configured for audio-only capture.
   - If the stream stops/errors, `CaptureManager` tears down and retries.

Audio writing is handled by `WAVWriter` (`Sources/WAVWriter.swift`):
- Lazily initialized on first audio buffer.
- Uses `AVAssetWriter(fileType: .wav)` to write 48kHz, 16-bit, stereo PCM WAV.
- Creates the output directory under the user’s Documents folder.

### LaunchAgent packaging model
- `scripts/install.sh` copies `build/audiocapture` to:
  `~/Library/Application Support/AudioCapture/audiocapture`
- It also materializes the plist template `LaunchAgent/com.audiocapture.daemon.plist` by replacing:
  - `BINARY_PATH_PLACEHOLDER`
  - `LOG_DIR_PLACEHOLDER`
  - `WORKING_DIR_PLACEHOLDER`
- The plist sets `ProcessType` to `Interactive`, which is a key requirement for reliable audio capture in the user session.

## Notes for making changes safely
- Anything that affects TCC identity/permissions (bundle id, signing identity, entitlements) tends to require re-granting Screen Recording permission; prefer keeping `com.audiocapture.daemon` stable during iteration.
- If you change install locations or plist keys, update `scripts/install.sh` and `LaunchAgent/com.audiocapture.daemon.plist` together.
