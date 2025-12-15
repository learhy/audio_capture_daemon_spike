import Foundation

struct AppConfig: Equatable {
    var checkPermissionsOnly: Bool = false
    var runForSeconds: Int? = nil
    var targetBundleId: String? = nil
    var outputDir: URL? = nil

    static func fromCommandLine() throws -> AppConfig {
        var cfg = AppConfig()

        // Very small argument parser (no external deps)
        // Supported:
        //   --check-permissions
        //   --run-for-seconds <N>
        //   --target-bundle-id <bundleId>
        //   --output-dir <path>
        var i = 1
        let args = CommandLine.arguments
        while i < args.count {
            let a = args[i]
            switch a {
            case "--check-permissions":
                cfg.checkPermissionsOnly = true
                i += 1
            case "--run-for-seconds":
                guard i + 1 < args.count, let n = Int(args[i + 1]), n > 0 else {
                    throw NSError(domain: "AppConfig", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "--run-for-seconds requires a positive integer"])
                }
                cfg.runForSeconds = n
                i += 2
            case "--target-bundle-id":
                guard i + 1 < args.count else {
                    throw NSError(domain: "AppConfig", code: 2,
                                  userInfo: [NSLocalizedDescriptionKey: "--target-bundle-id requires a value"])
                }
                cfg.targetBundleId = args[i + 1]
                i += 2
            case "--output-dir":
                guard i + 1 < args.count else {
                    throw NSError(domain: "AppConfig", code: 3,
                                  userInfo: [NSLocalizedDescriptionKey: "--output-dir requires a path"])
                }
                let raw = args[i + 1]
                // Expand ~ manually (Foundation doesn't do it automatically for file URLs)
                let expanded = (raw as NSString).expandingTildeInPath
                cfg.outputDir = URL(fileURLWithPath: expanded, isDirectory: true)
                i += 2
            case "-h", "--help":
                print(Self.helpText)
                Foundation.exit(0)
            default:
                throw NSError(domain: "AppConfig", code: 99,
                              userInfo: [NSLocalizedDescriptionKey: "Unknown argument: \(a)"])
            }
        }

        return cfg
    }

    static let helpText = """
    Usage: audiocapture [options]

    Options:
      --check-permissions           Check Screen Recording + Microphone readiness and exit.
      --run-for-seconds <N>         Run capture for N seconds, then exit.
      --target-bundle-id <bundleId> Override Teams detection and capture audio for this bundle id.
      --output-dir <path>           Write WAV output files under this directory (default: ~/Library/Logs/AudioCapture/recordings).
      -h, --help                    Show this help.
    """
}
