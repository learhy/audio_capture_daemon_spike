import Foundation
import ScreenCaptureKit
import AVFoundation

class CaptureManager {
    private let logger = DualLogger(category: "CaptureManager")
    private let permissionChecker = PermissionChecker()
    private let teamsDetector = TeamsDetector()
    private let config: AppConfig

    private var streamHandler: StreamHandler?
    private var isRunning = false

    init(config: AppConfig = AppConfig()) {
        self.config = config
    }

    func run() async {
        logger.info("CaptureManager starting...")
        isRunning = true

        // Main capture loop
        while isRunning {
            // 1. Check permissions (screen recording is required)
            let perms = await permissionChecker.ensureScreenPermission()
            guard perms.screenGranted else {
                logger.warning("Screen Recording permission not granted, waiting 60 seconds before retry...")
                try? await Task.sleep(for: .seconds(60))
                continue
            }

            // 2. Detect Teams (or overridden target)
            let targetLabel = config.targetBundleId ?? "(Teams auto-detect)"
            guard let app = await teamsDetector.findTeamsApplication(overrideBundleId: config.targetBundleId) else {
                logger.info("Target application not found (\(targetLabel)), waiting 10 seconds before retry...")
                try? await Task.sleep(for: .seconds(10))
                continue
            }

            logger.info("Found target application: \(app.applicationName) (bundleId=\(app.bundleIdentifier))")

            // 3. Start capture stream
            do {
                streamHandler = StreamHandler(application: app, outputDir: config.outputDir, micEnabled: perms.micGranted)
                try await streamHandler?.startCapture()
                logger.info("✅ Capture stream started successfully")

                // 3a. If running in timed mode, stop after N seconds and exit.
                if let seconds = config.runForSeconds {
                    logger.info("Timed run: will stop after \(seconds)s")
                    try? await Task.sleep(for: .seconds(seconds))
                    streamHandler?.stopCapture()
                    await streamHandler?.waitUntilStopped()
                    isRunning = false
                    streamHandler = nil
                    continue
                }

                // Otherwise keep running until stream stops or error occurs
                await streamHandler?.waitUntilStopped()

                logger.warning("Capture stream stopped, restarting...")
                streamHandler = nil

            } catch {
                logger.error("Failed to start capture: \(error.localizedDescription)")
                streamHandler = nil

                // Wait before retrying
                try? await Task.sleep(for: .seconds(30))
            }
        }

        logger.info("CaptureManager stopped")
    }

    func stop() {
        logger.info("Stopping CaptureManager...")
        isRunning = false
        streamHandler?.stopCapture()
    }
}
