import Foundation

/// Builds the `PATH` used to spawn mpm.
///
/// GUI apps launch with `PATH=/usr/bin:/bin:/usr/sbin:/sbin`, and mpm resolves
/// most manager binaries through `PATH` (only MacPorts, SDKMAN, and zerobrew
/// have hardcoded extra search paths upstream). Without this, Homebrew on
/// Apple Silicon would be invisible to the vendored mpm.
public enum PathResolver {
    /// Common manager locations, merged in after the login-shell `PATH`.
    public static let fallbackDirectories: [String] = [
        "/opt/homebrew/bin",
        "/opt/homebrew/sbin",
        "/usr/local/bin",
        "/usr/local/sbin",
        ("~/.cargo/bin" as NSString).expandingTildeInPath,
        ("~/.local/bin" as NSString).expandingTildeInPath,
        "/usr/bin",
        "/bin",
        "/usr/sbin",
        "/sbin",
    ]

    /// Captures the user's real `PATH` from a login shell, which also covers
    /// pyenv/nvm/rbenv-style version managers. Returns `nil` on any failure.
    public static func loginShellPATH(timeout: TimeInterval = 5) -> String? {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: shell)
        process.arguments = ["-l", "-c", "printf %s \"$PATH\""]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
            if process.isRunning {
                process.terminate()
            }
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return nil
        }
        let path = String(decoding: data, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }

    /// Deduplicated, order-preserving merge: login-shell `PATH` first, then
    /// the fallback directories, then whatever the current process holds.
    public static func mergedPATH(loginPATH: String?, processPATH: String?) -> String {
        var seen = Set<String>()
        var directories: [String] = []
        let candidates = split(loginPATH) + fallbackDirectories + split(processPATH)
        for directory in candidates where !directory.isEmpty {
            if seen.insert(directory).inserted {
                directories.append(directory)
            }
        }
        return directories.joined(separator: ":")
    }

    /// The full resolution: login shell capture merged with fallbacks and the
    /// inherited environment. Spawns a shell; call once and cache.
    public static func resolvedPATH() -> String {
        mergedPATH(
            loginPATH: loginShellPATH(),
            processPATH: ProcessInfo.processInfo.environment["PATH"]
        )
    }

    private static func split(_ path: String?) -> [String] {
        guard let path else {
            return []
        }
        return path.split(separator: ":").map(String.init)
    }
}
