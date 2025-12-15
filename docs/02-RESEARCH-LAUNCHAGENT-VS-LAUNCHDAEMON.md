# Research: LaunchAgent vs LaunchDaemon for Audio Capture

## Critical Distinction

The difference between LaunchAgent and LaunchDaemon is **fundamental** to solving the audio capture problem. This distinction was likely the root cause of the Python implementation failure.

## LaunchDaemon (❌ WRONG for Audio Capture)

### Characteristics
- **Runs as**: System/root user
- **Context**: System-wide, no user session
- **Location**: `/Library/LaunchDaemons/`
- **Loaded**: At system boot, before user login
- **User association**: None - runs outside any user context

### Why It Fails for Audio Capture
1. **No Audio Session**: Runs outside user's audio session
2. **No TCC Access**: Cannot access user's TCC (Transparency, Consent, and Control) permissions
3. **No GUI Association**: Cannot present permission dialogs
4. **No User Resources**: Cannot access user's application data, preferences
5. **Security Sandbox**: Heavily restricted by macOS security

### Use Cases (Not Applicable Here)
- System monitoring services
- Network services
- Background maintenance tasks
- Services that don't need user context

---

## LaunchAgent (✅ CORRECT for Audio Capture)

### Characteristics
- **Runs as**: Current logged-in user
- **Context**: Per-user, within user session
- **Location**: `~/Library/LaunchAgents/` (user-specific) or `/Library/LaunchAgents/` (all users)
- **Loaded**: When user logs in
- **User association**: Tied to specific user's login session

### Why It Works for Audio Capture
1. ✅ **User Audio Session**: Has access to user's audio session and devices
2. ✅ **TCC Permissions**: Can request and use user's TCC permissions (screen recording, microphone)
3. ✅ **User Context**: Runs with user's privileges and access rights
4. ✅ **GUI Capability**: Can present permission dialogs when needed (first run)
5. ✅ **Resource Access**: Can access user's Documents, application support directories

### Perfect for Our Use Case
- Captures audio from applications running in user's session (Teams)
- Uses ScreenCaptureKit with user's screen recording permission
- Saves files to user's home directory
- Operates transparently within user context

---

## LaunchAgent Configuration for Audio Capture

### Plist Location
```
~/Library/LaunchAgents/com.audiocapture.daemon.plist
```

### Essential Plist Keys

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <!-- Unique identifier -->
    <key>Label</key>
    <string>com.audiocapture.daemon</string>
    
    <!-- Path to executable -->
    <key>Program</key>
    <string>/Users/USERNAME/Library/Application Support/AudioCapture/audiocapture</string>
    
    <!-- Alternative: Program with arguments -->
    <key>ProgramArguments</key>
    <array>
        <string>/Users/USERNAME/Library/Application Support/AudioCapture/audiocapture</string>
        <string>--daemon-mode</string>
    </array>
    
    <!-- Run at load (when user logs in) -->
    <key>RunAtLoad</key>
    <true/>
    
    <!-- Keep alive - restart if crashes -->
    <key>KeepAlive</key>
    <true/>
    
    <!-- Or keep alive only if specific conditions met -->
    <key>KeepAlive</key>
    <dict>
        <!-- Restart if crashes -->
        <key>SuccessfulExit</key>
        <false/>
    </dict>
    
    <!-- Standard output/error logging -->
    <key>StandardOutPath</key>
    <string>/Users/USERNAME/Library/Logs/AudioCapture/stdout.log</string>
    
    <key>StandardErrorPath</key>
    <string>/Users/USERNAME/Library/Logs/AudioCapture/stderr.log</string>
    
    <!-- Working directory -->
    <key>WorkingDirectory</key>
    <string>/Users/USERNAME/Library/Application Support/AudioCapture</string>
    
    <!-- Environment variables (optional) -->
    <key>EnvironmentVariables</key>
    <dict>
        <key>AUDIO_CAPTURE_DATA_DIR</key>
        <string>/Users/USERNAME/Documents/AudioCapture</string>
    </dict>
    
    <!-- Process type - important for GUI access -->
    <key>ProcessType</key>
    <string>Interactive</string>
    
    <!-- Throttle restart intervals (optional) -->
    <key>ThrottleInterval</key>
    <integer>30</integer>
</dict>
</plist>
```

### Critical Configuration Notes

#### 1. ProcessType: Interactive
```xml
<key>ProcessType</key>
<string>Interactive</string>
```
- **Essential for GUI/audio access**
- Tells macOS this process may interact with user session
- Allows TCC permission dialogs to appear
- Maintains association with user's WindowServer

#### 2. RunAtLoad
```xml
<key>RunAtLoad</key>
<true/>
```
- Starts immediately when user logs in
- Ensures audio capture is ready from login

#### 3. KeepAlive Strategies

**Always Running (Recommended for Audio Capture):**
```xml
<key>KeepAlive</key>
<true/>
```
- Restarts automatically if process exits
- Ensures continuous audio capture capability

**On-Demand (Alternative):**
```xml
<key>KeepAlive</key>
<dict>
    <key>SuccessfulExit</key>
    <false/>
</dict>
```
- Only restarts if process crashes (non-zero exit)
- Allows graceful shutdown

#### 4. Logging Paths
- Must use user-accessible directories
- `~/Library/Logs/` is conventional
- Ensure directories exist before loading

---

## Permission Requirements for LaunchAgent

### File Permissions
```bash
# Plist must be readable by launchd
chmod 644 ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# Executable must have proper permissions
chmod 755 /path/to/audiocapture
```

### Ownership
```bash
# User-specific LaunchAgent: owned by user
chown $USER:staff ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# System-wide LaunchAgent (all users): owned by root
sudo chown root:wheel /Library/LaunchAgents/com.audiocapture.daemon.plist
```

---

## Loading and Managing the LaunchAgent

### Load Agent
```bash
# Load agent (starts it)
launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# Alternative: load and enable
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.audiocapture.daemon.plist
```

### Unload Agent
```bash
# Unload agent (stops it)
launchctl unload ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# Alternative: unload and disable
launchctl bootout gui/$(id -u)/com.audiocapture.daemon
```

### Check Status
```bash
# List all user agents
launchctl list | grep audiocapture

# Get detailed info
launchctl print gui/$(id -u)/com.audiocapture.daemon
```

### Restart Agent
```bash
# Kick (restart) the agent
launchctl kickstart -k gui/$(id -u)/com.audiocapture.daemon
```

### View Logs
```bash
# Real-time log viewing
tail -f ~/Library/Logs/AudioCapture/stdout.log
tail -f ~/Library/Logs/AudioCapture/stderr.log

# System logs (if using os_log)
log stream --predicate 'subsystem == "com.audiocapture.daemon"' --level debug
```

---

## Why Python Failed: Technical Deep Dive

### Python's Background Audio Issues

1. **Audio Library Architecture**
   - pyaudio, sounddevice, etc. use PortAudio under the hood
   - PortAudio uses Core Audio APIs but without proper session management
   - No native TCC permission handling

2. **Process Context**
   - Python interpreter runs but doesn't properly register with WindowServer
   - Audio session configuration fails silently in background
   - TCC permissions not properly associated with process

3. **Permission Database**
   - TCC database stores permissions by code signature
   - Python scripts don't have stable code signatures
   - Permissions requested by `python` binary, not specific script

4. **Audio Session Management**
   - Python libraries don't properly configure audio session for background operation
   - Audio devices become "unavailable" when not in foreground

### Swift's Advantages

1. **Native Framework Access**
   - Direct access to ScreenCaptureKit, AVFoundation
   - Proper audio session management APIs
   - Native TCC permission request handling

2. **Code Signing**
   - Compiled binary has stable code signature
   - TCC permissions properly associated
   - Persistent across launches

3. **Background Support**
   - ScreenCaptureKit designed for LaunchAgent context
   - Proper audio session configuration
   - Maintains access to audio when backgrounded

---

## Testing Background Operation

### Pre-Launch Tests
```bash
# 1. Verify plist syntax
plutil -lint ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# 2. Check file permissions
ls -l ~/Library/LaunchAgents/com.audiocapture.daemon.plist
ls -l /path/to/audiocapture

# 3. Test executable directly first
/path/to/audiocapture --test-mode
```

### Background Test Procedure
```bash
# 1. Load via launchctl
launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# 2. Verify it's running
launchctl list | grep audiocapture

# 3. Check logs immediately
tail -f ~/Library/Logs/AudioCapture/stderr.log

# 4. Verify audio capture is working
# - Start Teams meeting
# - Check output directory for .wav files
# - Verify files contain actual audio (not silence)

# 5. Test crash recovery
# - Kill process: killall audiocapture
# - Verify it restarts: launchctl list | grep audiocapture

# 6. Test login persistence
# - Log out and log back in
# - Verify agent auto-started: launchctl list | grep audiocapture
```

---

## Troubleshooting LaunchAgent Issues

### Agent Won't Start
```bash
# Check launchd error logs
log show --predicate 'subsystem == "com.apple.launchd"' --last 10m

# Verify plist is valid
plutil -lint ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# Check file paths exist
ls -l $(grep -A1 "Program</key>" ~/Library/LaunchAgents/com.audiocapture.daemon.plist | tail -1 | sed 's/.*<string>//;s/<\/string>//')
```

### Agent Starts But No Audio Capture
```bash
# Check TCC permissions
tccutil reset Microphone com.audiocapture.daemon
tccutil reset ScreenCapture com.audiocapture.daemon

# Verify code signature
codesign -dv /path/to/audiocapture

# Check application logs
cat ~/Library/Logs/AudioCapture/stderr.log
```

### Permission Denied Errors
- Verify code signing
- Check entitlements are embedded
- Verify Info.plist usage descriptions
- Re-grant TCC permissions in System Settings

---

## Best Practices

### 1. Graceful Degradation
- Check TCC permissions before attempting capture
- Log clear error messages when permissions missing
- Provide helper tool to guide user through permission grant

### 2. Resource Management
- Implement proper cleanup on SIGTERM
- Close file handles properly
- Stop capture streams before exit

### 3. Error Handling
- Comprehensive logging to stderr
- Use os_log for system log integration
- Include timestamps and context in logs

### 4. Installation Flow
1. Build and code sign executable
2. Create log directories
3. Copy executable to Application Support
4. Create and install plist
5. Load LaunchAgent
6. Trigger permission requests (may need foreground run first)
7. Verify background operation

---

## Summary

| Aspect | LaunchDaemon | LaunchAgent |
|--------|--------------|-------------|
| **User Context** | ❌ System/root | ✅ Logged-in user |
| **Audio Session** | ❌ No access | ✅ Full access |
| **TCC Permissions** | ❌ Cannot use | ✅ Can request and use |
| **GUI Dialogs** | ❌ Cannot show | ✅ Can show |
| **For Audio Capture** | ❌ Wrong choice | ✅ Correct choice |

**Recommendation**: Use LaunchAgent with `ProcessType: Interactive` for audio capture daemon.
