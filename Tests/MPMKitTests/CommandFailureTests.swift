import Foundation
import MPMKit
import Testing

struct CommandFailureTests {
    private static let usage = """
        Usage: mpm [OPTIONS] COMMAND [ARGS]...

        Error: Invalid value for '--timeout': 'soon' is not a valid integer range.
        """

    private static func failedCommand(stderr: String = usage) -> CommandFailure {
        CommandFailure(
            MPMServiceError.commandFailed(
                arguments: ["--no-color", "--shell-env", "--table-format", "json", "outdated"],
                exitCode: 2, stderr: stderr
            ))
    }

    /// The parts of a failed call: the command as a user types it, the whole
    /// output, since an error ends on its cause, and the exit code.
    @Test func failedCallKeepsItsCommandAndItsWholeOutput() {
        let traceback = (1...200).map { "  File \"basket_\($0).py\", in pick" }.joined(separator: "\n") + "\nValueError"
        let failure = Self.failedCommand(stderr: traceback)
        #expect(failure.command == "mpm --table-format json outdated")
        #expect(failure.output == traceback)
        #expect(failure.reason == "mpm exited with code 2.")
    }

    /// A call that the app stopped says so, whatever exit code mpm gave.
    @Test func timedOutCallGivesItsTime() {
        let failure = CommandFailure(
            MPMServiceError.timedOut(
                arguments: ["--no-color", "outdated"], timeout: MPMService.readTimeout, stderr: "warning: plum"
            ))
        #expect(failure.command == "mpm outdated")
        #expect(failure.output == "warning: plum")
        #expect(failure.reason == "mpm did not end within 15 minutes.")
    }

    /// The stream of an upgrade gives its exit code alone: its console already
    /// shows the command and the output.
    @Test func endedStreamGivesItsExitCode() {
        let failure = CommandFailure(ProcessRunnerError.exited(code: 1))
        #expect(failure == CommandFailure(reason: "mpm exited with code 1."))
        #expect(failure.command == nil)
        #expect(failure.output.isEmpty)
    }

    @Test func anotherErrorGivesItsDescription() {
        #expect(CommandFailure(MPMServiceError.emptyOutput).reason == "mpm produced no output.")
        #expect(
            CommandFailure(ProcessRunnerError.launchFailed("no such file")).reason
                == "Could not launch process: no such file")
    }

    /// An upgrade that opens no terminal gives its command, to run by hand.
    @Test func commandThatNeverRanHasNoOutput() {
        let failure = CommandFailure(command: "mpm --npm upgrade plum", reason: "No terminal opened.")
        #expect(failure.command == "mpm --npm upgrade plum")
        #expect(failure.output.isEmpty)
        #expect(failure.transcript == "$ mpm --npm upgrade plum\nNo terminal opened.")
    }

    /// A copy reads like the window of a terminal.
    @Test func transcriptGoesFromTheCommandToTheExitCode() {
        #expect(
            Self.failedCommand().transcript == """
                $ mpm --table-format json outdated
                \(Self.usage)
                mpm exited with code 2.
                """)
        #expect(
            Self.failedCommand(stderr: "").transcript == """
                $ mpm --table-format json outdated
                mpm exited with code 2.
                """)
        #expect(
            CommandFailure(reason: "The Settings block every manager.").transcript
                == "The Settings block every manager.")
    }

    @Test func transcriptOfARunningCommandHasNoEnd() {
        #expect(ShellPrompt.transcript("mpm outdated", output: "", end: nil) == "$ mpm outdated")
        #expect(ShellPrompt.transcript("mpm outdated", output: "\nplum\n", end: nil) == "$ mpm outdated\nplum")
    }

    /// Each hyphen of a command holds on to the character after it, and the
    /// words stay apart.
    @Test func wrappedCommandKeepsItsOptionsWhole() {
        let command = "mpm --cooldown best-effort --no-cask upgrade --all"
        let wrapping = ShellPrompt.wrapping(command)
        #expect(wrapping.components(separatedBy: "-").dropFirst().allSatisfy { $0.hasPrefix("\u{2060}") })
        #expect(wrapping.replacingOccurrences(of: "\u{2060}", with: "") == command)
        #expect(wrapping.split(separator: " ").count == command.split(separator: " ").count)
    }
}
