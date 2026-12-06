import Foundation

/// Locates the vendored mpm binary.
public enum MPMBinary {
    /// Environment variable overriding the binary location (development and
    /// diagnostics convenience).
    public static let overrideVariable = "MPM_APP_BINARY"

    /// Resolution order: explicit override, app-bundle resource for the host
    /// architecture, then a development walk-up to `vendor/bin/mpm`.
    public static func locate(fileManager: FileManager = .default) -> URL? {
        if let override = ProcessInfo.processInfo.environment[overrideVariable],
           !override.isEmpty {
            let url = URL(fileURLWithPath: override)
            if fileManager.isExecutableFile(atPath: url.path) {
                return url
            }
        }

        #if arch(arm64)
        let arch = "arm64"
        #else
        let arch = "x64"
        #endif
        if let bundled = Bundle.main.url(forResource: "mpm-\(arch)", withExtension: "bin"),
           fileManager.isExecutableFile(atPath: bundled.path) {
            return bundled
        }

        // Development fallback (`swift run` has no bundle): walk up from the
        // working directory looking for the checkout's vendor/bin/mpm.
        var folder = URL(fileURLWithPath: fileManager.currentDirectoryPath)
        for _ in 0..<8 {
            let candidate = folder.appendingPathComponent("vendor/bin/mpm")
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path {
                break
            }
            folder = parent
        }
        return nil
    }
}
