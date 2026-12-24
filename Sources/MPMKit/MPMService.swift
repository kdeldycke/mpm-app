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

/// Which managers an mpm call covers, as chosen in the Settings.
public enum ManagerSelection: Equatable, Sendable {
    /// Every manager mpm finds, which is mpm's own default.
    case all
    /// The listed managers only.
    case allow([String])
    /// Every manager mpm finds, except the listed ones.
    case block([String])

    /// mpm's selector flags: `--brew` selects a manager, `--no-brew` drops it.
    public var flags: [String] {
        switch self {
        case .all:
            return []
        case .allow(let managerIDs):
            return MPMService.selectorFlags(for: managerIDs)
        case .block(let managerIDs):
            return MPMService.deselectorFlags(for: managerIDs)
        }
    }

    /// An allow list with no manager covers nothing, where an mpm call with no
    /// selector covers every manager: such a call must not run.
    public var coversNothing: Bool {
        if case .allow(let managerIDs) = self {
            return managerIDs.isEmpty
        }
        return false
    }
}

/// What an upgrade does with a manager that cannot enforce the release-age
/// cooldown of the mpm configuration, as a keyword of mpm's `--cooldown`.
public enum CooldownPolicy: String, CaseIterable, Sendable {
    /// Upgrade such a manager anyway, without the safeguard.
    case bestEffort = "best-effort"
    /// Skip such a manager.
    case enforce
    /// Ignore the cooldown for every manager.
    case off
    /// Pass no keyword: the `policy` key of `[mpm.cooldown]` decides.
    case configuration

    /// The flags that select this policy.
    public var flags: [String] {
        self == .configuration ? [] : ["--cooldown", rawValue]
    }
}

/// High-level operations over the vendored mpm binary.
///
/// The app holds no logic of its own about package managers: it reads the
/// JSON reports of mpm and runs its subcommands. A change in how a manager is
/// listed or upgraded belongs in mpm. Upgrades run through mpm too, never
/// through the command line of a manager, so the configuration file of mpm
/// applies to them.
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

    /// First mpm release whose `--cooldown` accepts the `enforce`,
    /// `best-effort` and `off` keywords. An older binary rejects them.
    public static let cooldownKeywordsMinimumVersion = [8, 0, 0]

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

    /// mpm's per-manager deselector flags (`--no-brew`, `--no-npm`, ...).
    public nonisolated static func deselectorFlags(for managerIDs: [String]) -> [String] {
        managerIDs.map { "--no-\($0)" }
    }

    public nonisolated static func upgradeOneArguments(managerID: String, packageID: String) -> [String] {
        ["--no-color", "--\(managerID)", "upgrade", packageID]
    }

    public nonisolated static func upgradeManagerArguments(managerID: String) -> [String] {
        ["--no-color", "--\(managerID)", "upgrade", "--all"]
    }

    public nonisolated static func upgradeEverythingArguments(selection: ManagerSelection) -> [String] {
        ["--no-color"] + selection.flags + ["upgrade", "--all"]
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
    /// `--shell-env`.
    public nonisolated static func supportsShellEnv(version: String) -> Bool {
        isVersion(version, atLeast: shellEnvMinimumVersion)
    }

    /// Whether a parsed `mpm --version` answer accepts the policy keywords of
    /// `--cooldown`.
    public nonisolated static func supportsCooldownKeywords(version: String) -> Bool {
        isVersion(version, atLeast: cooldownKeywordsMinimumVersion)
    }

    /// Compares numeric components only, missing ones read as zero.
    nonisolated static func isVersion(_ version: String, atLeast minimum: [Int]) -> Bool {
        let components = version.split(separator: ".").map { Int($0) ?? 0 }
        for (index, floor) in minimum.enumerated() {
            let component = index < components.count ? components[index] : 0
            if component != floor {
                return component > floor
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

    /// The configuration file mpm reads. `--export-config` loads the
    /// configuration before it prints it, where `--version` exits first, and
    /// the debug log names the file it loads. Its JSON on standard output does
    /// not reflect every table, like `[mpm.cooldown]`, so it is left unread.
    public func configuration() async throws -> MPMConfiguration {
        let result = try await run(
            ["--no-color", "--verbosity", "DEBUG", "--export-config", "json"],
            timeout: Self.quickTimeout
        )
        return MPMConfiguration.parse(debugLog: result.stderrText)
    }

    public func managers() async throws -> [ManagerInfo] {
        let result = try await run(
            ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR", "--table-format", "json", "managers"],
            timeout: Self.readTimeout
        )
        return try ManagerInfo.decodeInventory(result.stdout)
    }

    /// The plugin's refresh sequence: best-effort `sync`, then `outdated`.
    ///
    /// Cancelling the calling task terminates the running mpm, and the call
    /// throws `CancellationError`.
    public func outdated(selection: ManagerSelection = .all, syncFirst: Bool = true) async throws -> OutdatedSnapshot {
        let selectors = selection.flags
        if syncFirst {
            // A sync failure must not block the outdated listing.
            _ = try? await run(
                ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR"] + selectors + ["sync"],
                timeout: Self.readTimeout
            )
            // The sync swallows the failure of a terminated mpm too.
            try Task.checkCancellation()
        }
        let result: ProcessResult
        do {
            result = try await run(
                ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR", "--table-format", "json"] + selectors
                    + ["outdated"],
                timeout: Self.readTimeout
            )
        } catch {
            // The termination of a cancelled task fails the command.
            try Task.checkCancellation()
            throw error
        }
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
