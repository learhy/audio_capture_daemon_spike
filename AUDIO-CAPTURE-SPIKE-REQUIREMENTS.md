# Technical Spike: Microsoft Teams Audio Capture Solution (macOS)

## Objective
Research, design, and implement a proof-of-concept solution for capturing both input and output audio from Microsoft Teams meetings on macOS, regardless of the audio device configuration used by the participant.

## Critical Requirements

### Audio Capture Requirements
- **Universal Device Support**: Must capture audio whether the user is using:
  - External headsets (USB, Bluetooth, or analog)
  - Computer's built-in microphone and speakers
  - Any combination of input/output devices
- **Bidirectional Capture**: Must capture both:
  - Outgoing audio (microphone/user speech)
  - Incoming audio (other meeting participants)
- **Output Format**: Audio must be saved as .wav files
- **Quality**: Maintain reasonable audio quality suitable for speech analysis or archival

### System Requirements
- **Daemon/Service Operation**: Solution must run as a background daemon/service that:
  - Starts automatically on user login
  - Runs persistently without requiring manual intervention
  - Handles system restarts gracefully
  - Operates with minimal system resource impact
  - **Critical**: Must maintain audio capture capability when running in background via launchctl

### Platform & Language
- **Target Platform**: macOS exclusively
- **Primary Language**: Swift
  - Swift provides native access to macOS frameworks (Core Audio, AVFoundation, ScreenCaptureKit)
  - Required for proper TCC permission handling and audio session management in background contexts
  - Enables proper code signing and entitlements configuration

## Previous Attempt Context

**Critical Background**: A Python-based solution was previously attempted but encountered a fatal blocker:
- The audio capture worked correctly when launched manually/interactively
- **Complete failure** when running as a daemon via launchctl - audio became unusable
- Root cause believed to be macOS permission/sandbox restrictions for background processes accessing audio

**Key Lessons**:
- Python audio libraries (pyaudio, sounddevice, etc.) could not properly maintain audio access in background daemon context
- TCC (Transparency, Consent, and Control) permissions were not handled correctly
- Audio session management failed when process ran without GUI association

**This Spike Must Address**:
- Proper LaunchAgent configuration (not LaunchDaemon - critical distinction)
- TCC permission handling for microphone and system audio access in background
- Code signing and entitlement requirements for audio access
- Audio session management that works in background/daemon contexts
- macOS security model compliance for background audio capture

## Research Phase

Before implementing any solution, conduct thorough research on available approaches:

1. **macOS Audio Capture Methods**: Investigate and document the following approaches:
   
   **Core Audio / AVFoundation**:
   - `AVAudioEngine` for audio routing and capture
   - `AVCaptureSession` for microphone input
   - Audio taps and routing capabilities
   - Background audio session management
   
   **ScreenCaptureKit** (macOS 12.3+):
   - `SCContentSharingPicker` and `SCShareableContent`
   - System audio capture capabilities (can capture application audio including Teams)
   - Permission model and TCC integration
   - Background operation support
   
   **BlackHole/Virtual Audio Devices**:
   - Open-source virtual audio driver (BlackHole)
   - Loopback audio routing
   - Installation and configuration complexity
   - Reliability in daemon context
   
   **Audio Server Tap**:
   - Lower-level Core Audio APIs
   - `kAudioDevicePropertyDeviceUID` and audio device management
   - System-wide audio capture capabilities
   
   **Third-Party Frameworks**:
   - Any Swift packages or frameworks designed for this purpose
   - Audio hijacking libraries

2. **LaunchAgent vs LaunchDaemon Deep Dive**:
   - **LaunchAgent**: Runs in user context, per-user basis, can access user's audio session
   - **LaunchDaemon**: Runs as system/root, no user audio session access
   - Configuration plist requirements for each
   - When audio access works vs fails for each approach
   - GUI session association requirements

3. **TCC Permission Handling**:
   - Required entitlements for microphone access
   - Required entitlements for screen recording (if using ScreenCaptureKit)
   - How to request permissions before backgrounding
   - Permission persistence across launches
   - Code signing requirements for TCC
   - Info.plist usage descriptions required

4. **Technical Feasibility Analysis**: For each method, evaluate:
   - Does it work in LaunchAgent background context? (Critical requirement)
   - Reliability across different hardware configurations
   - Performance overhead
   - Installation complexity (including code signing, notarization if needed)
   - Maintenance requirements
   - Potential conflicts with Teams or macOS updates
   - Security/privacy implications
   - User permission flow (acceptable UX or too intrusive?)

5. **Comparison Matrix**: Create a scoring matrix comparing methods across:
   - **Background daemon compatibility** (weighted heavily)
   - Ease of implementation
   - Reliability score (0-10)
   - Resource usage
   - Cross-device compatibility
   - Permission/security model complexity
   - Risk of breaking with Teams/macOS updates
   - User setup friction

## Design Phase

Based on research findings, create:

1. **Architecture Document**: Detail the proposed solution architecture including:
   - Component diagram
   - Data flow (from Teams audio → capture → .wav file)
   - LaunchAgent configuration and lifecycle management
   - Permission request flow and timing
   - Code signing and entitlements configuration
   - File storage strategy (naming, rotation, cleanup)
   - Error handling and recovery mechanisms
   - Logging strategy for debugging background issues

2. **Permission Strategy**:
   - When/how to request TCC permissions
   - Handling permission denial or revocation
   - User communication about required permissions
   - Detecting permission state before attempting capture

3. **Testing Strategy**: Design a comprehensive test plan covering:
   - Different audio device configurations
   - Various Teams meeting scenarios (1:1, group calls, with screen sharing)
   - **Critical**: Verification that capture works when launched via launchctl
   - Edge cases (device switching mid-call, connection drops, system sleep/wake)
   - Permission scenarios (granted, denied, revoked mid-session)
   - macOS version compatibility (test on supported macOS versions)
   - Performance benchmarks (CPU, memory, disk I/O)
   - System restart and auto-launch verification

## Implementation Phase

### Automated Testing Framework
Create a testing harness that can:

1. **Setup Tests**:
   - Automatically build and code sign the Swift application
   - Install LaunchAgent plist
   - Configure test environment
   - Verify permissions are granted (or guide tester to grant them)
   - Set up test Teams meetings or use synthetic audio streams

2. **Execute Tests**:
   - Launch service via launchctl (simulate real-world usage)
   - Initiate test scenarios
   - Monitor system resources during capture
   - Verify audio capture is actually occurring (not silent/broken)
   - Log all events and errors to accessible location

3. **Validation**:
   - Verify .wav files are created with correct:
     - File format specifications
     - Sample rate, bit depth, channels
     - Duration matching expected capture period
   - Analyze audio content:
     - Silence detection (ensure not capturing empty audio)
     - Frequency analysis (verify actual speech/audio content present)
     - Volume levels (ensure audio is not clipped or inaudible)
   - Confirm bidirectional capture (input and output streams present)
   - Verify files created when running as LaunchAgent match quality of foreground execution

4. **Results Analysis**:
   - Generate automated test reports including:
     - Success/failure rates
     - Audio quality metrics
     - Performance statistics
     - Permission handling success
     - Background operation reliability
     - Error logs and stack traces
   - Compare results across different methods tested
   - **Critical comparison**: Foreground vs LaunchAgent execution results
   - Produce recommendation based on data

### Deliverables

1. **Swift Implementation**:
   - Complete Xcode project or Swift Package
   - Well-documented source code
   - Code signing configuration
   - Entitlements file with all required permissions

2. **LaunchAgent Configuration**:
   - Properly configured .plist file
   - Installation script
   - Uninstallation script
   - Instructions for loading/unloading agent

3. **Build & Deployment**:
   - Build script (including code signing)
   - Installation procedure
   - User permission grant walkthrough
   - Troubleshooting guide

4. **Automated Test Suite**:
   - Test execution instructions
   - Scripts to verify LaunchAgent operation
   - Audio validation tools

5. **Documentation**:
   - Test results and analysis report
   - Final recommendation with:
     - Chosen approach and justification
     - Known limitations
     - Deployment considerations
     - macOS version compatibility notes
     - Permission requirements and user setup flow
     - Future improvement suggestions

## Constraints and Considerations

- **Background operation is non-negotiable**: If a method doesn't work via launchctl, it's not viable
- **Minimize manual intervention**: Tests should run end-to-end with minimal human involvement
- **Document assumptions**: Clearly state any assumptions made during development
- **Error visibility**: Ensure logging is comprehensive enough to diagnose background daemon issues
- **Code signing**: Document any code signing or notarization requirements
- **macOS versions**: Specify minimum macOS version supported and test on multiple versions if possible
- **Privacy note**: This solution will capture meeting audio - include guidance on:
  - Legal/compliance considerations
  - User notification requirements (may be legally required)
  - Data retention policies
  - Consent mechanisms

## Getting Started

1. **Research Phase**:
   - Begin with investigation of macOS-specific audio capture APIs
   - Pay special attention to ScreenCaptureKit (newer, designed for this use case)
   - Document LaunchAgent vs LaunchDaemon differences thoroughly
   - Research TCC permission requirements and code signing needs

2. **Prototype Phase**:
   - Document findings in structured format (markdown)
   - Propose 2-3 most promising approaches for prototype development
   - Seek approval/feedback before proceeding to implementation
   - Build simple test: can we capture audio in background via launchctl?

3. **Implementation Phase**:
   - Build automated tests alongside each prototype
   - **Critical test**: Launch via launchctl and verify audio quality
   - Run comparative analysis across all prototypes
   - Provide final recommendation based on empirical test results

4. **Validation Phase**:
   - Test with actual Teams meetings
   - Verify across different audio device configurations
   - Ensure LaunchAgent auto-starts on login and captures correctly
   - Document any user setup requirements

---

**Note to AI Assistant**: 

Please start with Step 1 of the research phase. Your first task is to provide a comprehensive analysis of macOS-specific audio capture methods, with particular focus on:

1. Which methods can successfully capture audio when running as a LaunchAgent via launchctl
2. TCC permission requirements and how to request them properly in Swift
3. ScreenCaptureKit capabilities for system audio capture (this may be the most promising approach)
4. Code signing and entitlement requirements for each approach

The previous Python failure was due to background daemon audio access issues. Your research should specifically address how to avoid this problem using Swift and native macOS APIs.