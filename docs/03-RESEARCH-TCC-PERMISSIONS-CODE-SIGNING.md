# Research: TCC Permissions and Code Signing for Audio Capture

## Overview

TCC (Transparency, Consent, and Control) is macOS's permission framework for accessing sensitive user data and capabilities. Proper TCC handling is **essential** for background audio capture and was a key failure point in the Python implementation.

---

## Required TCC Permissions

### 1. Screen Recording Permission (Primary)

**Why Required:**
- ScreenCaptureKit requires Screen Recording permission to capture application audio
- This permission covers both screen content AND system audio capture
- Must be granted for the specific executable (by code signature)

**User Experience:**
- User sees: "AudioCapture would like to record this computer's screen"
- Permission granted in: System Settings > Privacy & Security > Screen Recording
- Permission persists across app launches (stored in TCC database by code signature)

**First Request:**
```swift
// Request happens automatically when trying to access SCShareableContent
do {
    let content = try await SCShareableContent.excludingDesktopWindows(false, 
                                                                       onScreenWindowsOnly: false)
    // If permission granted, this succeeds
} catch {
    // If permission denied or not yet granted, this throws
    print("Screen recording permission required")
}
```

**Checking Permission Status:**
```swift
import ScreenCaptureKit

func checkScreenCapturePermission() async -> Bool {
    do {
        // Attempt to get shareable content
        _ = try await SCShareableContent.excludingDesktopWindows(false, 
                                                                 onScreenWindowsOnly: false)
        return true
    } catch {
        return false
    }
}
```

### 2. Microphone Permission (Optional, for Mic Capture)

**Why It Might Be Needed:**
- If using AVAudioEngine to capture microphone separately
- For our use case, ScreenCaptureKit captures everything including mic
- May still be required depending on implementation approach

**User Experience:**
- User sees: "AudioCapture would like to access the microphone"
- Permission granted in: System Settings > Privacy & Security > Microphone

**Request in Info.plist:**
```xml
<key>NSMicrophoneUsageDescription</key>
<string>Required to capture your voice during Teams meetings for recording purposes.</string>
```

**Programmatic Check:**
```swift
import AVFoundation

func checkMicrophonePermission() -> AVAudioSession.RecordPermission {
    return AVAudioSession.sharedInstance().recordPermission
}

func requestMicrophonePermission() async -> Bool {
    await withCheckedContinuation { continuation in
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            continuation.resume(returning: granted)
        }
    }
}
```

---

## Info.plist Requirements

### Minimum Required Keys

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <!-- Bundle Information -->
    <key>CFBundleIdentifier</key>
    <string>com.audiocapture.daemon</string>
    
    <key>CFBundleName</key>
    <string>AudioCapture</string>
    
    <key>CFBundleVersion</key>
    <string>1.0.0</string>
    
    <key>CFBundleShortVersionString</key>
    <string>1.0.0</string>
    
    <key>CFBundleExecutable</key>
    <string>audiocapture</string>
    
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    
    <!-- TCC Permission Descriptions -->
    <key>NSMicrophoneUsageDescription</key>
    <string>AudioCapture needs microphone access to record your voice during Teams meetings.</string>
    
    <!-- Note: ScreenCaptureKit doesn't have a specific usage description key -->
    <!-- The permission dialog is automatic when accessing SCShareableContent -->
    
    <!-- Background Modes (if needed) -->
    <key>UIBackgroundModes</key>
    <array>
        <string>audio</string>
    </array>
    
    <!-- High resolution capability (for ScreenCaptureKit) -->
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
```

### Where Info.plist Goes

For command-line tools (our case):
```
AudioCapture/
├── Sources/
│   └── main.swift
├── Resources/
│   └── Info.plist
└── Package.swift
```

Or for bundled application:
```
AudioCapture.app/
└── Contents/
    ├── MacOS/
    │   └── audiocapture
    └── Info.plist
```

---

## Entitlements

### Required Entitlements File

**AudioCapture.entitlements:**
```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <!-- Audio Input (Microphone) -->
    <key>com.apple.security.device.audio-input</key>
    <true/>
    
    <!-- For hardened runtime (required for notarization) -->
    <key>com.apple.security.cs.allow-unsigned-executable-memory</key>
    <false/>
    
    <key>com.apple.security.cs.allow-dyld-environment-variables</key>
    <false/>
    
    <key>com.apple.security.cs.disable-library-validation</key>
    <false/>
    
    <!-- If using network features -->
    <key>com.apple.security.network.client</key>
    <true/>
    
    <!-- File system access (for saving .wav files) -->
    <key>com.apple.security.files.user-selected.read-write</key>
    <true/>
    
    <!-- Or more permissive if needed -->
    <key>com.apple.security.files.downloads.read-write</key>
    <true/>
</dict>
</plist>
```

### Entitlements Explanation

1. **com.apple.security.device.audio-input**
   - Declares app needs microphone access
   - Required even if using ScreenCaptureKit
   - Must match TCC permission request

2. **Hardened Runtime Flags**
   - Required for modern macOS apps
   - Needed for notarization (if distributing outside org)
   - Restrictive settings preferred for security

3. **File Access**
   - Needed to write .wav files to user's directory
   - Can be more permissive in dev, but be specific in production

---

## Code Signing

### Why Code Signing is Critical

1. **TCC Database Keying**: Permissions stored by code signature
2. **Binary Identity**: macOS verifies app identity across launches
3. **LaunchAgent Requirement**: Unsigned binaries may not work reliably as LaunchAgent
4. **User Trust**: System verifies app hasn't been tampered with

### Development Signing (For Testing)

```bash
# Create self-signed certificate (one-time setup)
# Open Keychain Access > Certificate Assistant > Create Certificate
# Name: "AudioCapture Dev"
# Type: Code Signing
# Check: Let me override defaults
# Continue through, make sure it's in "login" keychain

# Sign the binary
codesign --force --sign "AudioCapture Dev" \
         --entitlements AudioCapture.entitlements \
         --timestamp \
         --options runtime \
         build/audiocapture

# Verify signature
codesign -dv --verbose=4 build/audiocapture
```

### Production Signing (Apple Developer)

```bash
# List available signing identities
security find-identity -v -p codesigning

# Sign with Developer ID
codesign --force --sign "Developer ID Application: Your Name (TEAM_ID)" \
         --entitlements AudioCapture.entitlements \
         --timestamp \
         --options runtime \
         build/audiocapture

# Verify deep signature
codesign --verify --deep --strict --verbose=2 build/audiocapture
```

### Hardened Runtime

**What it is:**
- Security feature requiring explicit entitlements for sensitive operations
- Required for notarization
- Enabled with `--options runtime` flag

**Implications:**
- Can't load unsigned libraries
- Can't execute unsigned code
- Must explicitly declare all capabilities in entitlements

---

## Code Signing Configuration in Swift Package

### Package.swift Configuration

Unfortunately, Swift Package Manager doesn't directly support code signing. You need to sign after building:

```swift
// Package.swift
// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "AudioCapture",
    platforms: [.macOS(.v13)],  // macOS 13+ for ScreenCaptureKit
    products: [
        .executable(name: "audiocapture", targets: ["AudioCapture"])
    ],
    targets: [
        .executableTarget(
            name: "AudioCapture",
            resources: [
                .copy("Info.plist")
            ]
        )
    ]
)
```

### Build and Sign Script

**build-and-sign.sh:**
```bash
#!/bin/bash
set -e

BINARY_NAME="audiocapture"
SIGNING_IDENTITY="AudioCapture Dev"  # Or your Developer ID
ENTITLEMENTS="AudioCapture.entitlements"
BUILD_DIR=".build/release"
OUTPUT_DIR="build"

echo "Building release binary..."
swift build -c release

echo "Creating output directory..."
mkdir -p "$OUTPUT_DIR"

echo "Copying binary..."
cp "$BUILD_DIR/$BINARY_NAME" "$OUTPUT_DIR/$BINARY_NAME"

echo "Signing binary..."
codesign --force \
         --sign "$SIGNING_IDENTITY" \
         --entitlements "$ENTITLEMENTS" \
         --timestamp \
         --options runtime \
         "$OUTPUT_DIR/$BINARY_NAME"

echo "Verifying signature..."
codesign -dv --verbose=4 "$OUTPUT_DIR/$BINARY_NAME"

echo "✅ Build and signing complete!"
echo "Binary location: $OUTPUT_DIR/$BINARY_NAME"
```

---

## Permission Request Flow

### First Run Experience

1. **User launches app** (or LaunchAgent loads it)
2. **App attempts ScreenCaptureKit access**
3. **System shows permission dialog**: "AudioCapture would like to record this computer's screen"
4. **User clicks "Allow"** (or "Don't Allow")
5. **If denied**: App logs error, provides instructions
6. **If allowed**: Permission stored in TCC database, app proceeds

### Subsequent Runs

1. **LaunchAgent loads app**
2. **macOS checks TCC database** (by code signature)
3. **Permission found**: Access granted automatically
4. **App proceeds** without user interaction

### Permission Denial Handling

```swift
import ScreenCaptureKit
import os.log

let logger = Logger(subsystem: "com.audiocapture.daemon", category: "permissions")

func ensurePermissions() async -> Bool {
    logger.info("Checking screen recording permission...")
    
    do {
        let content = try await SCShareableContent.excludingDesktopWindows(false,
                                                                           onScreenWindowsOnly: false)
        logger.info("✅ Screen recording permission granted")
        return true
    } catch {
        logger.error("❌ Screen recording permission denied or unavailable")
        logger.error("Error: \(error.localizedDescription)")
        
        // Log instructions for user
        logger.info("Please grant screen recording permission in System Settings:")
        logger.info("System Settings > Privacy & Security > Screen Recording")
        logger.info("Enable the checkbox next to AudioCapture")
        
        return false
    }
}
```

---

## TCC Database

### Understanding the TCC Database

**Location**: `/Library/Application Support/com.apple.TCC/TCC.db` (system) and `~/Library/Application Support/com.apple.TCC/TCC.db` (user)

**Key Points:**
- SQLite database
- Stores permissions by code signature hash
- **DO NOT** manually modify (System Integrity Protection prevents this)
- If code signature changes, permissions reset

### Testing Permission Reset

```bash
# Reset screen recording permission for specific app
tccutil reset ScreenCapture com.audiocapture.daemon

# Reset microphone permission
tccutil reset Microphone com.audiocapture.daemon

# Reset all permissions for app
tccutil reset All com.audiocapture.daemon
```

---

## Common Issues and Solutions

### Issue 1: Permissions Not Persisting

**Symptom**: Permission dialog appears every time app runs

**Causes:**
1. Binary not code signed
2. Code signature changes between runs (rebuilding without proper signing)
3. Bundle identifier mismatch

**Solution:**
```bash
# Ensure consistent signing
codesign --force --sign "AudioCapture Dev" \
         --entitlements AudioCapture.entitlements \
         --options runtime \
         build/audiocapture

# Verify signature is stable
codesign -dv build/audiocapture
```

### Issue 2: Permission Dialog Never Appears

**Symptom**: App tries to access ScreenCaptureKit but no permission dialog shown

**Causes:**
1. Running as LaunchAgent without `ProcessType: Interactive`
2. No GUI session association
3. Info.plist missing or not embedded

**Solution:**
```xml
<!-- In LaunchAgent plist -->
<key>ProcessType</key>
<string>Interactive</string>
```

### Issue 3: "Operation Not Permitted" Error

**Symptom**: Error when trying to access audio/screen despite permissions

**Causes:**
1. Entitlements not embedded in binary
2. Code signature invalid
3. App sandboxed without proper entitlements

**Solution:**
```bash
# Check entitlements are embedded
codesign -d --entitlements :- build/audiocapture

# Should show XML with entitlements
# If empty, signing didn't include entitlements file
```

### Issue 4: Background Capture Fails

**Symptom**: Works when run interactively, fails as LaunchAgent

**Causes:**
1. Using LaunchDaemon instead of LaunchAgent
2. Missing `ProcessType: Interactive`
3. Permission granted to wrong executable

**Solution:**
- Use LaunchAgent in `~/Library/LaunchAgents/`
- Set `ProcessType: Interactive`
- Ensure permission granted to final installed location

---

## Testing Checklist

### Pre-Launch Verification

```bash
# 1. Verify code signature
codesign -dv --verbose=4 build/audiocapture

# 2. Check entitlements embedded
codesign -d --entitlements :- build/audiocapture | grep -A5 "audio-input"

# 3. Verify binary is executable
file build/audiocapture
chmod +x build/audiocapture

# 4. Test direct execution first
./build/audiocapture --test-mode
```

### Permission Testing

```bash
# 1. Reset all permissions
tccutil reset ScreenCapture com.audiocapture.daemon
tccutil reset Microphone com.audiocapture.daemon

# 2. Run app - should prompt for permissions
./build/audiocapture

# 3. Grant permissions in System Settings

# 4. Verify permissions granted
# Check system logs:
log show --predicate 'subsystem == "com.apple.TCC"' --last 5m
```

### LaunchAgent Permission Testing

```bash
# 1. Install LaunchAgent
cp build/audiocapture ~/Library/Application\ Support/AudioCapture/
cp LaunchAgent/com.audiocapture.daemon.plist ~/Library/LaunchAgents/

# 2. Load LaunchAgent
launchctl load ~/Library/LaunchAgents/com.audiocapture.daemon.plist

# 3. Check it's running
launchctl list | grep audiocapture

# 4. Monitor logs for permission errors
tail -f ~/Library/Logs/AudioCapture/stderr.log

# 5. Verify audio capture working (check for .wav files)
ls -lht ~/Documents/AudioCapture/
```

---

## Best Practices

### 1. Development Workflow
- Use consistent signing identity
- Don't rebuild without re-signing
- Test permissions reset between iterations
- Keep entitlements minimal but sufficient

### 2. User Communication
- Clear logging when permissions denied
- Provide specific instructions (which setting, where to find it)
- Handle denial gracefully (don't crash)
- Consider helper tool to open System Settings

### 3. Production Deployment
- Use Developer ID for distribution
- Consider notarization for wider distribution
- Test on clean system without pre-granted permissions
- Document permission requirements clearly

### 4. Debugging
- Use extensive logging (os_log)
- Log permission checks at startup
- Monitor TCC system logs
- Verify code signature after installation

---

## Summary

| Component | Requirement | Purpose |
|-----------|-------------|---------|
| **Screen Recording Permission** | Required | Enables ScreenCaptureKit audio capture |
| **Microphone Permission** | Optional | If using AVAudioEngine separately |
| **Code Signing** | Required | TCC permission persistence |
| **Entitlements** | Required | Declare required capabilities |
| **Info.plist** | Required | Usage descriptions |
| **Hardened Runtime** | Recommended | Security and notarization |
| **ProcessType: Interactive** | Required | LaunchAgent GUI/audio access |

**Key Takeaway**: Every piece must be in place for background audio capture to work reliably. The Python failure was likely due to missing or improper TCC handling at the process signature level.
