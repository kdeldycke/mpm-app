import Foundation

public enum MPMServiceError: Error, LocalizedError {
    case emptyOutput
    case commandFailed(arguments: [String], exitCode: Int32, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .emptyOutput:
            return "mpm produced no output."
        case .commandFailed(let arguments, let exitCode, let stderr):
            let command = MPMService.displayCommand(arguments)
            let detail = stderr.isEmpty ? "" : "\n\(stderr.prefix(500))"
            return "\(command) failed with exit code \(exitCode).\(detail)"
        }
    }
}

/// High-level operations over the vendored mpm binary.
///
/// Reads (`version`, `managers`, `outdated`) run directly; mutating commands
/// (upgrades) are funneled through a strictly serial queue since package
/// managers are not concurrency-safe.
public actor MPMService {
    /// Full sweeps legitimately take minutes on slow managers.
    public static let readTimeout: TimeInterval = 900
    public static let quickTimeout: TimeInterval = 120

    /// First mpm release accepting `--shell-env`, which makes mpm adopt the
    /// environment of the login shell itself, `.zshrc` included, before it
    /// looks for managers. The `PathResolver` merge stays as the fallback for
    /// an older binary, which rejects the option as unknown.
    public static let shellEnvMinimumVersion = [8, 0, 0]

    public let binary: URL
    private let queue = SerialTaskQueue()
    private var cachedEnvironment: [String: String]?
    private var cachedShellEnvFlags: [String]?

    public init(binary: URL) {
        self.binary = binary
    }

    // MARK: Command construction.

    /// mpm's per-manager selector flags (`--brew`, `--npm`, ...). An empty
    /// selection means "all managers", mpm's own default.
    public nonisolated static func selectorFlags(for managerIDs: [String]) -> [String] {
        managerIDs.map { "--\($0)" }
    }

    public nonisolated static func upgradeOneArguments(managerID: String, packageID: String) -> [String] {
        ["--no-color", "--\(managerID)", "upgrade", packageID]
    }

    public nonisolated static func upgradeManagerArguments(managerID: String) -> [String] {
        ["--no-color", "--\(managerID)", "upgrade", "--all"]
    }

    public nonisolated static func upgradeEverythingArguments(managerIDs: [String]) -> [String] {
        ["--no-color"] + selectorFlags(for: managerIDs) + ["upgrade", "--all"]
    }

    /// Human-typeable form of an invocation, with internal flags hidden
    /// (command transparency, minus the noise).
    public nonisolated static func displayCommand(_ arguments: [String]) -> String {
        let internalFlags: Set<String> = ["--no-color", "--shell-env"]
        return (["mpm"] + arguments.filter { !internalFlags.contains($0) })
            .joined(separator: " ")
    }

    /// Extracts a dotted version number from `mpm --version` output,
    /// tolerating prefixes and suffixes (like `.dev0`), same spirit as
    /// bar_plugin.py.
    public nonisolated static func parseVersion(from output: String) -> String? {
        var current = ""
        var candidate: String?
        for character in output {
            if character.isNumber || character == "." {
                current.append(character)
            } else {
                if current.contains("."), current.first?.isNumber == true {
                    candidate = current
                    break
                }
                current = ""
            }
        }
        if candidate == nil, current.contains("."), current.first?.isNumber == true {
            candidate = current
        }
        guard let candidate else {
            return nil
        }
        return candidate.trimmingCharacters(in: CharacterSet(charactersIn: "."))
    }

    /// Whether a parsed `mpm --version` answer is recent enough for
    /// `--shell-env`. Numeric components only, missing ones read as zero.
    public nonisolated static func supportsShellEnv(version: String) -> Bool {
        let components = version.split(separator: ".").map { Int($0) ?? 0 }
        for (index, minimum) in shellEnvMinimumVersion.enumerated() {
            let component = index < components.count ? components[index] : 0
            if component != minimum {
                return component > minimum
            }
        }
        return true
    }

    /// `--shell-env` when the vendored binary accepts it, nothing otherwise.
    /// Probed once per service, through the version call.
    private func shellEnvFlags() async -> [String] {
        if let cachedShellEnvFlags {
            return cachedShellEnvFlags
        }
        let version = try? await version()
        let flags = version.map { Self.supportsShellEnv(version: $0) ? ["--shell-env"] : [] } ?? []
        cachedShellEnvFlags = flags
        return flags
    }

    // MARK: Read operations.

    public func version() async throws -> String {
        let result = try await run(["--no-color", "--version"], timeout: Self.quickTimeout)
        guard let version = Self.parseVersion(from: result.stdoutText) else {
            throw MPMServiceError.emptyOutput
        }
        return version
    }

    public func managers() async throws -> [ManagerInfo] {
        let result = try await run(
            ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR", "--table-format", "json", "managers"],
            timeout: Self.readTimeout
        )
        return try ManagerInfo.decodeInventory(result.stdout)
    }

    /// The plugin's refresh sequence: best-effort `sync`, then `outdated`.
    public func outdated(managerIDs: [String] = [], syncFirst: Bool = true) async throws -> OutdatedSnapshot {
        let selectors = Self.selectorFlags(for: managerIDs)
        if syncFirst {
            // A sync failure must not block the outdated listing.
            _ = try? await run(
                ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR"] + selectors + ["sync"],
                timeout: Self.readTimeout
            )
        }
        let result = try await run(
            ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR", "--table-format", "json"] + selectors + ["outdated"],
            timeout: Self.readTimeout
        )
        guard !result.stdout.isEmpty else {
            throw MPMServiceError.emptyOutput
        }
        return try OutdatedSnapshot.decode(result.stdout)
    }

    // MARK: Mutating operations.

    /// Streams one upgrade invocation, serialized behind every previously
    /// enqueued mutating command. Cancelling the consuming task terminates
    /// the underlying process.
    public nonisolated func upgradeStream(arguments: [String]) -> AsyncThrowingStream<OutputLine, Error> {
        AsyncThrowingStream<OutputLine, Error> { continuation in
            let task = Task {
                do {
                    try await self.runSerializedStreaming(arguments: arguments) { line in
                        continuation.yield(line)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in
                task.cancel()
            }
        }
    }

    private func runSerializedStreaming(
        arguments: [String],
        onLine: @escaping @Sendable (OutputLine) -> Void
    ) async throws {
        let environment = environment()
        let binary = binary
        let arguments = await shellEnvFlags() + arguments
        try await queue.enqueue {
            for try await line in ProcessRunner.stream(
                executable: binary,
                arguments: arguments,
                environment: environment
            ) {
                onLine(line)
            }
        }
    }

    // MARK: Plumbing.

    /// Process environment with the `PATH` a login shell would have. Computed
    /// once per service since it spawns a shell.
    private func environment() -> [String: String] {
        if let cachedEnvironment {
            return cachedEnvironment
        }
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = PathResolver.resolvedPATH()
        cachedEnvironment = environment
        return environment
    }

    private func run(_ arguments: [String], timeout: TimeInterval) async throws -> ProcessResult {
        let result = try await ProcessRunner.run(
            executable: binary,
            arguments: arguments,
            environment: environment(),
            timeout: timeout
        )
        guard result.exitCode == 0 else {
            throw MPMServiceError.commandFailed(
                arguments: arguments,
                exitCode: result.exitCode,
                stderr: result.stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
            )
        }
        return result
    }
}
