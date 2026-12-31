import Foundation

public enum MPMServiceError: Error, LocalizedError {
    case emptyOutput
    case commandFailed(arguments: [String], exitCode: Int32, stderr: String)
    /// The app stopped a call that ran for longer than its `timeout`, in seconds.
    case timedOut(arguments: [String], timeout: TimeInterval, stderr: String)

    public var errorDescription: String? {
        switch self {
        case .emptyOutput:
            return "mpm produced no output."
        case .commandFailed(let arguments, let exitCode, let stderr):
            let command = MPMService.displayCommand(arguments)
            let detail = stderr.isEmpty ? "" : "\n\(stderr.prefix(500))"
            return "\(command) failed with exit code \(exitCode).\(detail)"
        case .timedOut(let arguments, let timeout, _):
            return "\(MPMService.displayCommand(arguments)): \(MPMService.timeoutLine(timeout))"
        }
    }

    /// Whether mpm stopped because its selectors drop every manager it finds.
    public var isNoManagerSelected: Bool {
        if case .commandFailed(_, _, let stderr) = self {
            return stderr.contains("No manager selected")
        }
        return false
    }
}

/// What mpm does with a manager that has no rule of its own, a manager that it
/// finds later included.
public enum ManagerPolicy: String, Sendable {
    /// Use the manager.
    case acceptAll
    /// Leave the manager out.
    case blockAll

    /// The policy when the defaults hold none: the one of mpm itself.
    public static let appDefault = ManagerPolicy.acceptAll
}

/// What the Settings say about one manager.
public enum ManagerRule: Sendable {
    /// Follow the default policy.
    case followPolicy
    /// Use the manager, whatever the default policy.
    case accept
    /// Leave the manager out, whatever the default policy.
    case block
}

/// The managers that the Settings let mpm use: the default policy, and the
/// managers with a rule of their own.
///
/// The user defaults keep each set as a list of IDs, with commas.
public struct ManagerRules: Equatable, Sendable {
    public let policy: ManagerPolicy
    /// The IDs of the managers on *Accept*.
    public private(set) var accepted: Set<String>
    /// The IDs of the managers on *Block*. A list written with `defaults` can
    /// repeat an ID of the other one: this one wins.
    public private(set) var blocked: Set<String>

    public init(policy: ManagerPolicy, accepted: String = "", blocked: String = "") {
        self.policy = policy
        self.accepted = Self.ids(in: accepted)
        self.blocked = Self.ids(in: blocked)
    }

    /// The rules of a user of `0.4.0`, which kept the managers whose switch
    /// differed from the default policy.
    public init(policy: ManagerPolicy, exceptions: String) {
        switch policy {
        case .acceptAll:
            self.init(policy: policy, blocked: exceptions)
        case .blockAll:
            self.init(policy: policy, accepted: exceptions)
        }
    }

    public subscript(managerID: String) -> ManagerRule {
        get {
            if blocked.contains(managerID) {
                return .block
            }
            return accepted.contains(managerID) ? .accept : .followPolicy
        }
        set {
            accepted.remove(managerID)
            blocked.remove(managerID)
            switch newValue {
            case .followPolicy:
                break
            case .accept:
                accepted.insert(managerID)
            case .block:
                blocked.insert(managerID)
            }
        }
    }

    /// The same rules, but for these managers, which all take `rule`.
    public func setting(_ managerIDs: [String], to rule: ManagerRule) -> ManagerRules {
        var changed = self
        for managerID in managerIDs {
            changed[managerID] = rule
        }
        return changed
    }

    /// The managers with a rule of their own.
    public var ruled: Set<String> {
        accepted.union(blocked)
    }

    /// Whether mpm uses a manager.
    public func uses(_ managerID: String) -> Bool {
        switch self[managerID] {
        case .followPolicy:
            return policy == .acceptAll
        case .accept:
            return true
        case .block:
            return false
        }
    }

    /// The managers that an mpm call covers. A manager on *Accept* needs no
    /// selector under the accept-all policy, where `--brew` would drop every
    /// other manager.
    public var selection: ManagerSelection {
        switch policy {
        case .acceptAll:
            return blocked.isEmpty ? .all : .block(blocked.sorted())
        case .blockAll:
            return .allow(accepted.subtracting(blocked).sorted())
        }
    }

    /// Whether the rules leave mpm no manager to use.
    ///
    /// - Parameter found: The managers that mpm finds, as far as the app knows
    ///   them. A manager that is not in this set can still follow the default
    ///   policy, so an empty set answers for an allow list only.
    public func blockEveryManager(of found: Set<String>) -> Bool {
        selection.coversNothing || !found.isEmpty && !found.contains(where: uses)
    }

    /// The list of these IDs, as the user defaults keep it.
    public static func list(of ids: Set<String>) -> String {
        ids.sorted().joined(separator: ",")
    }

    private static func ids(in list: String) -> Set<String> {
        Set(
            list.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )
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

    /// How a call of mpm ended, in the words of the script that runs an upgrade
    /// in a terminal.
    public nonisolated static func exitLine(_ exitCode: Int32) -> String {
        "mpm exited with code \(exitCode)."
    }

    /// Why the app stopped a call of mpm that ran for longer than `timeout`, in
    /// seconds.
    public nonisolated static func timeoutLine(_ timeout: TimeInterval) -> String {
        "mpm did not end within \(Int(timeout / 60)) minutes."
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
    ///
    /// A nil version, of an mpm that has not answered, counts as the one of the
    /// bundled mpm, which accepts the option. Without it, an upgrade can miss a
    /// manager with no word of it, where an older mpm rejects it with an error.
    public nonisolated static func supportsShellEnv(version: String?) -> Bool {
        version.map { isVersion($0, atLeast: shellEnvMinimumVersion) } ?? true
    }

    /// Whether a parsed `mpm --version` answer accepts the policy keywords of
    /// `--cooldown`. A nil version counts as in `supportsShellEnv(version:)`:
    /// without its keyword, an upgrade ignores the cooldown policy of the Settings.
    public nonisolated static func supportsCooldownKeywords(version: String?) -> Bool {
        version.map { isVersion($0, atLeast: cooldownKeywordsMinimumVersion) } ?? true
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
    /// Probed through the version call, and kept once that call answers: the
    /// stop of a check can stop it too.
    private func shellEnvFlags() async -> [String] {
        if let cachedShellEnvFlags {
            return cachedShellEnvFlags
        }
        guard let version = try? await version() else {
            return []
        }
        let flags = Self.supportsShellEnv(version: version) ? ["--shell-env"] : []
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

    /// The managers that macOS can run, the ones that mpm does not find
    /// included. The narrower view of mpm takes as long: it looks for the same
    /// managers.
    public func managers() async throws -> [ManagerInfo] {
        let result = try await run(
            ["--no-color"] + shellEnvFlags()
                + ["--verbosity", "ERROR", "--table-format", "json", "managers", "--view", "supported"],
            timeout: Self.readTimeout
        )
        return try ManagerInfo.decodeInventory(result.stdout)
    }

    /// The plugin's refresh sequence: best-effort `sync`, then `outdated`.
    ///
    /// Cancelling the calling task interrupts the running mpm, and the call
    /// throws `CancellationError`.
    public func outdated(selection: ManagerSelection = .all, syncFirst: Bool = true) async throws -> OutdatedSnapshot {
        let selectors = selection.flags
        if syncFirst {
            // A sync failure must not block the outdated listing.
            _ = try? await run(
                ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR"] + selectors + ["sync"],
                timeout: Self.readTimeout
            )
            // `try?` also drops the cancellation, which stops the whole check.
            try Task.checkCancellation()
        }
        let result = try await run(
            ["--no-color"] + shellEnvFlags() + ["--verbosity", "ERROR", "--table-format", "json"] + selectors
                + ["outdated"],
            timeout: Self.readTimeout
        )
        guard !result.stdout.isEmpty else {
            throw MPMServiceError.emptyOutput
        }
        return try OutdatedSnapshot.decode(result.stdout)
    }

    // MARK: Mutating operations.

    /// Streams one upgrade invocation, serialized behind every previously
    /// enqueued mutating command. Cancelling the consuming task ends the
    /// stream at once, but not mpm: mpm completes the upgrade, and the next
    /// command waits for its end.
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
        // The exit code does not tell a cancelled call, nor one that ran out of
        // time: an interrupted mpm can exit with code 0.
        try Task.checkCancellation()
        let stderr = result.stderrText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.timedOut else {
            throw MPMServiceError.timedOut(arguments: arguments, timeout: timeout, stderr: stderr)
        }
        guard result.exitCode == 0 else {
            throw MPMServiceError.commandFailed(
                arguments: arguments, exitCode: result.exitCode, stderr: stderr
            )
        }
        return result
    }
}
