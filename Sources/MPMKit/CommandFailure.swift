import Foundation

/// The `$` prompt of a shell, before each command line that the app shows: in
/// the tooltip of an upgrade, in its console and in its terminal, and in the
/// error of a call that failed. The line then reads as a command to type. A copy
/// of the command alone leaves it out.
public enum ShellPrompt {
    public static let symbol = "$"

    /// A command line behind the prompt.
    public static func line(_ command: String) -> String {
        "\(symbol) \(command)"
    }

    /// A command for a view that wraps it: a line then ends between two words,
    /// and not after a hyphen of an option like `--table-format`. Only for the
    /// eye: a copy takes the command itself.
    public static func wrapping(_ command: String) -> String {
        command.replacingOccurrences(of: "-", with: "-\u{2060}")
    }

    /// A whole run of a command, as a terminal shows it: the command line, what
    /// the command printed, then how it ended.
    ///
    /// - Parameter end: How the command ended, or nil while it runs.
    public static func transcript(_ command: String, output: String, end: String?) -> String {
        [line(command), output.trimmingCharacters(in: .newlines), end ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }
}

/// A call of mpm that gave the app no answer, in the parts that the app shows:
/// see `CommandFailureView`.
public struct CommandFailure: Equatable, Sendable {
    /// The command line, as a user types it, or nil when there is none to show,
    /// like for a check that the Settings leave no manager.
    public let command: String?
    /// What mpm printed on standard error.
    public let output: String
    /// Why the call failed, in one sentence, like the exit code of mpm.
    public let reason: String

    private init(command: String?, output: String, reason: String) {
        self.command = command
        self.output = output
        self.reason = reason
    }

    /// A failure with no output, like the one of a command that never ran.
    public init(command: String? = nil, reason: String) {
        self.init(command: command, output: "", reason: reason)
    }

    public init(_ error: Error) {
        switch error {
        case MPMServiceError.commandFailed(let arguments, let exitCode, let stderr):
            self.init(
                command: MPMService.displayCommand(arguments),
                output: stderr,
                reason: MPMService.exitLine(exitCode)
            )
        case MPMServiceError.timedOut(let arguments, let timeout, let stderr):
            self.init(
                command: MPMService.displayCommand(arguments),
                output: stderr,
                reason: MPMService.timeoutLine(timeout)
            )
        case ProcessRunnerError.exited(let exitCode):
            self.init(reason: MPMService.exitLine(exitCode))
        default:
            self.init(reason: error.localizedDescription)
        }
    }

    /// The whole failure as one text, for a bug report.
    public var transcript: String {
        guard let command else {
            return reason
        }
        return ShellPrompt.transcript(command, output: output, end: reason)
    }
}
