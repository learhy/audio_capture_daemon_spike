import Foundation
import ScreenCaptureKit

class TeamsDetector {
    private let logger = DualLogger(category: "TeamsDetector")

    // Known Teams bundle identifiers
    private let teamsBundleIds = [
        "com.microsoft.teams2",      // New Teams
        "com.microsoft.teams",        // Classic Teams
        "com.microsoft.teams.classic" // Alternate classic identifier
    ]

    /// Finds Microsoft Teams by default, or a specific bundle id if provided.
    func findTeamsApplication(overrideBundleId: String? = nil) async -> SCRunningApplication? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false,
                                                                               onScreenWindowsOnly: false)

            if let overrideBundleId {
                if let app = content.applications.first(where: { $0.bundleIdentifier == overrideBundleId }) {
                    logger.info("Found target app with bundle ID: \(overrideBundleId)")
                    logger.info("Application name: \(app.applicationName)")
                    return app
                }

                logger.warning("Target bundle id not found: \(overrideBundleId)")
                return nil
            }

            // Try to find Teams by bundle identifier
            for bundleId in teamsBundleIds {
                if let teamsApp = content.applications.first(where: { $0.bundleIdentifier == bundleId }) {
                    logger.info("Found Teams with bundle ID: \(bundleId)")
                    logger.info("Application name: \(teamsApp.applicationName)")
                    return teamsApp
                }
            }

            // Try to find Teams by application name (fallback)
            if let teamsApp = content.applications.first(where: {
                $0.applicationName.lowercased().contains("teams")
            }) {
                logger.info("Found Teams by name: \(teamsApp.applicationName)")
                logger.info("Bundle ID: \(teamsApp.bundleIdentifier)")
                return teamsApp
            }

            logger.debug("Teams application not found in \(content.applications.count) running apps")
            return nil

        } catch {
            logger.error("Error querying shareable content: \(error.localizedDescription)")
            return nil
        }
    }
    
    func listAllApplications() async {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false,
                                                                               onScreenWindowsOnly: false)
            logger.info("=== Running Applications ===")
            for app in content.applications {
                logger.info("  - \(app.applicationName) (\(app.bundleIdentifier))")
            }
            logger.info("=== Total: \(content.applications.count) applications ===")
        } catch {
            logger.error("Error listing applications: \(error.localizedDescription)")
        }
    }
}
