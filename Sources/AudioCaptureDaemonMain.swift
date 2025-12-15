import Foundation
import ScreenCaptureKit
import AppKit
import Darwin

@main
struct AudioCaptureDaemon {
    private static let logger = DualLogger(category: "main")
    private static var signalSources: [DispatchSourceSignal] = []

    @MainActor
    static func main() async {
        // ScreenCaptureKit ultimately depends on CoreGraphics' connection to WindowServer.
        // In a command-line executable, that CoreGraphics/AppKit initialization may not have
        // happened yet, which can trigger CGInitialization.c assertions (did_initialize).
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        let config: AppConfig
        do {
            config = try AppConfig.fromCommandLine()
        } catch {
            logger.error("Argument error: \(error.localizedDescription)")
            print(AppConfig.helpText)
            Darwin.exit(2)
        }

        logger.info("AudioCapture Daemon starting...")
        logger.info("Version: 1.0.0")
        logger.info("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        
        // Boost process priority for real-time audio processing (especially important for background operation)
        setpriority(PRIO_PROCESS, 0, -10)
        
        // Set thread to user-interactive QoS for better scheduling
        pthread_set_qos_class_self_np(QOS_CLASS_USER_INTERACTIVE, 0)

        // Special mode: permissions preflight (for scripts/test harness)
        if config.checkPermissionsOnly {
            let pc = PermissionChecker()
            let status = await pc.checkPermissions()
            if status.screenGranted {
                logger.info("✅ Screen Recording: granted")
            } else {
                logger.error("❌ Screen Recording: NOT granted")
            }
            if status.micGranted {
                logger.info("✅ Microphone: granted")
            } else {
                logger.warning("⚠️ Microphone: NOT granted")
            }

            // Exit codes:
            // 0 = screen granted (mic may be missing)
            // 10 = screen missing
            Darwin.exit(status.screenGranted ? 0 : 10)
        }

        // Create capture manager
        let captureManager = CaptureManager(config: config)

        // Setup signal handlers for graceful shutdown
        setupSignalHandlers(captureManager: captureManager)

        // Run the capture loop
        await captureManager.run()

        logger.info("AudioCapture Daemon exiting")
    }

    static func setupSignalHandlers(captureManager: CaptureManager) {
        let logger = DualLogger(category: "signal")

        // Use DispatchSourceSignal so we can run Swift code (stopCapture/finalize) instead of calling exit(0).
        signal(SIGINT, SIG_IGN)
        signal(SIGTERM, SIG_IGN)

        let sigint = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
        sigint.setEventHandler {
            logger.info("Received SIGINT, requesting graceful shutdown...")
            captureManager.stop()
        }
        sigint.resume()

        let sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        sigterm.setEventHandler {
            logger.info("Received SIGTERM, requesting graceful shutdown...")
            captureManager.stop()
        }
        sigterm.resume()

        // IMPORTANT: retain the sources; if they deallocate, signals won't be delivered.
        Self.signalSources = [sigint, sigterm]
    }
}
