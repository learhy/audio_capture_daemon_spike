# Architecture Design: Audio Capture Daemon

## Solution Overview

**Approach**: ScreenCaptureKit-based audio capture running as a LaunchAgent

**Key Decision**: Use ScreenCaptureKit to capture Microsoft Teams application audio, saving bidirectional audio streams to WAV files, running persistently as a macOS LaunchAgent.

---

## System Architecture

### High-Level Components

```
┌─────────────────────────────────────────────────────────────┐
│                         macOS User Session                   │
│                                                              │
│  ┌────────────────┐                                         │
│  │ Microsoft Teams│                                         │
│  │   Application  │                                         │
│  └────────┬───────┘                                         │
│           │ Audio (input + output)                          │
│           ▼                                                  │
│  ┌──────────────────────────────────────┐                  │
│  │    ScreenCaptureKit Framework        │                  │
│  │  (System Audio Capture)              │                  │
│  └──────────────┬───────────────────────┘                  │
│                 │ Audio buffers                             │
│                 ▼                                            │
│  ┌──────────────────────────────────────┐                  │
│  │   AudioCapture Daemon (Swift)        │                  │
│  │   - Stream management                │                  │
│  │   - Buffer processing                │                  │
│  │   - WAV file writer                  │                  │
│  │   - Teams detection                  │                  │
│  └──────────────┬───────────────────────┘                  │
│                 │ Write WAV                                 │
│                 ▼                                            │
│  ┌──────────────────────────────────────┐                  │
│  │  ~/Documents/AudioCapture/           │                  │
│  │    meeting_YYYY-MM-DD_HH-MM-SS.wav   │                  │
│  └──────────────────────────────────────┘                  │
│                                                              │
└─────────────────────────────────────────────────────────────┘

         LaunchAgent (runs on user login)
```

### Component Breakdown

#### 1. AudioCapture Daemon (Swift Executable)

**Responsibilities:**
- Initialize ScreenCaptureKit capture stream
- Detect and monitor Microsoft Teams application
- Receive audio buffer callbacks
- Convert audio buffers to WAV format
- Manage file lifecycle (create, rotate, close)
- Handle errors and logging
- Respond to system signals (SIGTERM, SIGINT)

**Key Classes/Modules:**
- `CaptureManager`: Orchestrates overall capture lifecycle
- `TeamsDetector`: Monitors for Teams application
- `StreamHandler`: Manages ScreenCaptureKit stream
- `WAVWriter`: Writes audio buffers to WAV files
- `PermissionChecker`: Verifies TCC permissions
- `LogManager`: Structured logging

#### 2. LaunchAgent

**Responsibilities:**
- Start daemon on user login
- Restart daemon if it crashes
- Provide logging infrastructure
- Manage environment variables

**Configuration:**
- Plist file in `~/Library/LaunchAgents/`
- ProcessType: Interactive (for audio access)
- KeepAlive: true (continuous operation)

#### 3. Installation Scripts

**Components:**
- Build and sign script
- Installation script
- Uninstallation script
- Permission helper

---

## Data Flow

### 1. Startup Sequence

```
1. LaunchAgent loads daemon on user login
   │
   ▼
2. Daemon starts, initializes logging
   │
   ▼
3. Check TCC permissions (screen recording)
   │
   ├─ Granted ─────▶ Continue
   │
   └─ Denied ──────▶ Log error, wait, retry
   │
   ▼
4. Query SCShareableContent for Teams app
   │
   ├─ Teams found ──▶ Continue
   │
   └─ Not found ────▶ Monitor, retry every 10s
   │
   ▼
5. Create SCStream with audio configuration
   │
   ▼
6. Start capture stream
   │
   ▼
7. Ready: waiting for audio buffers
```

### 2. Audio Capture Flow

```
Teams produces audio
   │
   ▼
ScreenCaptureKit captures audio buffer
   │
   ▼
SCStreamOutput callback invoked
   │
   ▼
Daemon receives CMSampleBuffer
   │
   ▼
Extract audio data from buffer
   │
   ▼
Check if WAV file open
   │
   ├─ No ──▶ Create new WAV file
   │          (filename: meeting_YYYY-MM-DD_HH-MM-SS.wav)
   │
   ▼
Write audio samples to WAV file
   │
   ▼
Flush buffer periodically
```

### 3. File Management

**File Naming:**
```
meeting_2024-12-12_14-30-45.wav
```

**Rotation Strategy:**
- New file created when:
  - First audio detected (no current file)
  - Silence detected for > 5 minutes (meeting ended)
  - File size exceeds 500MB
  - Manual trigger (if needed)

**Cleanup Strategy:**
- Keep last 30 days of recordings
- Optional: compress older files
- User-configurable retention policy

### 4. Shutdown Sequence

```
SIGTERM or SIGINT received
   │
   ▼
Stop capture stream
   │
   ▼
Flush all audio buffers
   │
   ▼
Close WAV file
   │
   ▼
Log shutdown complete
   │
   ▼
Exit gracefully
```

---

## Permission Strategy

### First-Time Setup

**Goal**: Get screen recording permission before backgrounding

**Flow:**
1. User runs installation script
2. Script builds and signs binary
3. Script runs binary interactively (foreground)
4. Binary requests SCShareableContent access
5. macOS shows permission dialog
6. User grants permission
7. Binary confirms permission granted
8. Script installs LaunchAgent
9. LaunchAgent loads (permission already granted)

**Helper Script:**
```bash
./scripts/first-run-permissions.sh
```

This script:
- Builds the daemon
- Runs it in foreground to trigger permission dialog
- Waits for user to grant permission
- Validates permission granted
- Installs LaunchAgent only after permission confirmed

### Permission Verification

**On Every Launch:**
```swift
func ensurePermissions() async -> Bool {
    do {
        _ = try await SCShareableContent.excludingDesktopWindows(false,
                                                                 onScreenWindowsOnly: false)
        logger.info("✅ Screen recording permission granted")
        return true
    } catch {
        logger.error("❌ Screen recording permission denied")
        logger.error("Please grant permission in: System Settings > Privacy & Security > Screen Recording")
        return false
    }
}
```

### Permission Denial Handling

**If permission denied:**
1. Log clear error message with instructions
2. Wait 60 seconds
3. Retry permission check
4. Repeat (with exponential backoff)
5. Continue running (ready to capture once permission granted)

**Do NOT:**
- Exit immediately
- Spam permission requests
- Silently fail

---

## Error Handling

### Error Categories

#### 1. Permission Errors
**Examples:**
- Screen recording permission denied
- TCC database issue

**Handling:**
- Log detailed error
- Provide user instructions
- Retry with backoff
- Continue running (wait for permission grant)

#### 2. Teams Detection Errors
**Examples:**
- Teams not running
- Teams bundle ID changed

**Handling:**
- Log warning (not error)
- Retry detection every 10 seconds
- Continue running (ready when Teams starts)

#### 3. Stream Errors
**Examples:**
- Stream creation failed
- Stream stopped unexpectedly
- Audio buffer errors

**Handling:**
- Log error details
- Attempt to restart stream
- If persistent: exit and let LaunchAgent restart process

#### 4. File System Errors
**Examples:**
- Disk full
- Permission denied writing file
- Path doesn't exist

**Handling:**
- Log critical error
- Try alternate path (temp directory)
- If unavailable: buffer in memory (limited)
- Alert user via log

### Logging Strategy

**Log Levels:**
- **Debug**: Detailed flow (buffer counts, timing)
- **Info**: Normal operations (stream started, file created)
- **Warning**: Recoverable issues (Teams not found, retrying)
- **Error**: Failures (permission denied, stream error)
- **Critical**: Fatal errors (disk full, cannot write)

**Log Destinations:**
1. **stderr**: Captured by LaunchAgent to `~/Library/Logs/AudioCapture/stderr.log`
2. **os_log**: System unified logging (for debugging)

**Log Format:**
```
[2024-12-12 14:30:45] [INFO] [CaptureManager] Stream started successfully
[2024-12-12 14:30:46] [DEBUG] [StreamHandler] Received audio buffer: 4096 samples
[2024-12-12 14:35:00] [WARNING] [TeamsDetector] Teams application not found, retrying...
[2024-12-12 14:35:02] [ERROR] [PermissionChecker] Screen recording permission denied
```

---

## WAV File Specification

### Format Details

```
Format:        WAV (RIFF)
Sample Rate:   48000 Hz
Bit Depth:     16-bit signed PCM
Channels:      2 (stereo)
Byte Order:    Little-endian
```

### File Structure

```
RIFF Header (12 bytes)
├─ "RIFF" (4 bytes)
├─ File size - 8 (4 bytes)
└─ "WAVE" (4 bytes)

Format Chunk (24 bytes)
├─ "fmt " (4 bytes)
├─ Chunk size: 16 (4 bytes)
├─ Audio format: 1 (PCM) (2 bytes)
├─ Channels: 2 (2 bytes)
├─ Sample rate: 48000 (4 bytes)
├─ Byte rate: 192000 (4 bytes)
├─ Block align: 4 (2 bytes)
└─ Bits per sample: 16 (2 bytes)

Data Chunk (variable)
├─ "data" (4 bytes)
├─ Data size (4 bytes)
└─ Audio samples (variable)
```

### Implementation

Use `AVFoundation.AVAssetWriter` for WAV creation:
```swift
let assetWriter = try AVAssetWriter(url: fileURL, fileType: .wav)
let audioSettings: [String: Any] = [
    AVFormatIDKey: kAudioFormatLinearPCM,
    AVSampleRateKey: 48000,
    AVNumberOfChannelsKey: 2,
    AVLinearPCMBitDepthKey: 16,
    AVLinearPCMIsFloatKey: false,
    AVLinearPCMIsBigEndianKey: false
]
```

---

## Testing Strategy

### Unit Testing

**Components to Test:**
- WAVWriter: Verify correct WAV file structure
- TeamsDetector: Mock SCShareableContent responses
- PermissionChecker: Mock permission states
- Buffer processing: Verify audio data integrity

**Framework**: XCTest

### Integration Testing

**Scenarios:**
1. End-to-end: Teams audio → WAV file
2. Permission denial → recovery
3. Teams not running → detection when started
4. Stream interruption → restart
5. Disk space handling

### Background Operation Testing (Critical)

**Test Procedure:**
```bash
# 1. Build and install
./scripts/build-and-sign.sh
./scripts/install.sh

# 2. Load via LaunchAgent
launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# 3. Verify running
launchctl list | grep audiocapture

# 4. Start Teams meeting

# 5. Verify WAV file created
ls -lh ~/Documents/AudioCapture/

# 6. Play WAV file and verify audio quality
afplay ~/Documents/AudioCapture/meeting_*.wav

# 7. Check for silence or corruption
ffmpeg -i ~/Documents/AudioCapture/meeting_*.wav -af volumedetect -f null /dev/null
```

### Automated Test Suite

**Components:**
1. **Build Validator**: Verifies binary signed correctly
2. **Permission Simulator**: Tests various permission states
3. **Audio Analyzer**: Validates WAV files contain real audio
4. **Performance Monitor**: Tracks CPU/memory usage
5. **Background Tester**: Verifies LaunchAgent operation

---

## Performance Considerations

### Resource Targets

| Metric | Target | Measurement |
|--------|--------|-------------|
| CPU Usage | < 5% average | Activity Monitor |
| Memory | < 100MB | Activity Monitor |
| Disk I/O | < 1MB/s | iostat |
| Latency | < 100ms buffer | Custom metrics |

### Optimization Strategies

1. **Buffer Management**
   - Use ring buffer for audio samples
   - Batch writes to disk (every 1s or 48000 samples)
   - Avoid memory allocations in audio callback

2. **File I/O**
   - Use buffered writes
   - Flush periodically (not every buffer)
   - Pre-allocate file space if possible

3. **Teams Detection**
   - Cache Teams application reference
   - Poll only when needed (not every second)
   - Use notifications if available

4. **Thread Management**
   - Dedicated audio processing thread
   - Separate I/O thread
   - Main thread for coordination only

---

## Security Considerations

### Privacy

**Audio Capture:**
- Captures ALL audio from Teams (both parties)
- Users MUST be informed
- Consider legal requirements (consent, notification)

**Data Storage:**
- WAV files stored in user's Documents folder
- Unencrypted (consider encryption for production)
- User controls retention

### Code Signing

**Requirements:**
- Binary must be signed for TCC permissions
- Entitlements must be embedded
- Hardened runtime for security

**Recommendations:**
- Use Apple Developer ID for distribution
- Consider notarization for wider deployment
- Implement code integrity checks

### Sandboxing

**Current Approach:** Not sandboxed (for ScreenCaptureKit access)

**Considerations:**
- Sandboxing limits ScreenCaptureKit capabilities
- May revisit if Apple adds sandbox support
- Document security posture clearly

---

## Deployment

### Installation Process

1. **Pre-requisites:**
   - macOS 13.0+ (Ventura)
   - Administrator access (for code signing setup)

2. **Build:**
   ```bash
   ./scripts/build-and-sign.sh
   ```

3. **First-time Permission Grant:**
   ```bash
   ./scripts/first-run-permissions.sh
   ```

4. **Install LaunchAgent:**
   ```bash
   ./scripts/install.sh
   ```

5. **Verify:**
   ```bash
   ./scripts/verify-installation.sh
   ```

### Uninstallation

```bash
./scripts/uninstall.sh
```

**Steps:**
1. Unload LaunchAgent
2. Remove plist
3. Remove binary
4. Optionally remove logs and captured files
5. Optionally reset TCC permissions

---

## Future Improvements

### Phase 1 (This Spike)
- ✅ Research and architecture
- ✅ Basic implementation
- ✅ LaunchAgent integration
- ✅ Background operation testing

### Phase 2 (Post-Spike)
- Enhanced Teams detection (multiple Teams versions)
- Audio quality monitoring
- Automatic audio analysis (silence detection)
- Cloud upload integration
- User configuration file
- GUI for status/control

### Phase 3 (Production)
- Encryption at rest
- Notarization
- Automatic updates
- User consent flow
- Legal compliance features

---

## Known Limitations

1. **macOS Version**: Requires macOS 13.0+ (ScreenCaptureKit)
2. **Permission UX**: Screen recording permission seems invasive (no alternative)
3. **Teams Detection**: Relies on bundle ID (could break with updates)
4. **Audio Only**: Cannot distinguish individual speakers in multi-party calls
5. **No Transcription**: Just raw audio capture, no processing

---

## Success Criteria

### Must Have
- ✅ Captures audio from Teams meetings
- ✅ Works when running as LaunchAgent via launchctl
- ✅ Saves audio as valid WAV files
- ✅ Handles permissions correctly
- ✅ Restarts automatically if crashed

### Should Have
- ✅ Detects Teams automatically
- ✅ Handles Teams not running gracefully
- ✅ Creates separate files per meeting
- ✅ Comprehensive logging

### Nice to Have
- ⚠️ Audio quality analysis
- ⚠️ Configurable retention policy
- ⚠️ Status GUI
- ⚠️ Notification when permission denied

---

## Conclusion

This architecture addresses the Python implementation's failures by:
1. Using native ScreenCaptureKit (designed for background operation)
2. Proper TCC permission handling with code signing
3. LaunchAgent (not LaunchDaemon) for user context
4. Comprehensive error handling and logging
5. Automated testing of background operation

The design prioritizes reliability in background mode while maintaining code simplicity and debuggability.
