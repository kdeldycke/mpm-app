import Foundation
import MPMKit
import Testing

struct ProcessRunnerTests {
    private static let sleep = URL(fileURLWithPath: "/bin/sleep")

    /// A run cancelled while its process runs interrupts the process: the call
    /// returns long before the process would end.
    @Test func cancellationInterruptsTheProcess() async throws {
        let start = Date()
        let task = Task {
            try await ProcessRunner.run(executable: Self.sleep, arguments: ["10"])
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        let result = try await task.value
        #expect(result.exitCode == SIGINT)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    /// A run in a task cancelled before its process starts interrupts the
    /// process as soon as it starts.
    @Test func cancellationBeforeTheStartInterruptsTheProcess() async throws {
        let start = Date()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ProcessRunner.run(executable: Self.sleep, arguments: ["10"])
        }
        let result = try await task.value
        #expect(result.exitCode == SIGINT)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    /// A cancelled run leaves its process the time to stop the commands that it
    /// started. Like mpm, this shell runs its command in a process group of its
    /// own, which no signal to the shell reaches, and stops it on an interrupt.
    @Test(.timeLimit(.minutes(1))) func cancelledProcessStopsItsCommands() async throws {
        let pidFile = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            try? FileManager.default.removeItem(at: pidFile)
        }
        let script = """
            set -m
            sleep 10 >/dev/null 2>&1 &
            trap 'kill $!; wait; exit 0' INT
            echo $! > '\(pidFile.path)'
            wait
            """
        let task = Task {
            try await ProcessRunner.run(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script])
        }
        var command: pid_t?
        while command == nil {
            try await Task.sleep(for: .milliseconds(50))
            let written = try? String(contentsOf: pidFile, encoding: .utf8)
            command = written.flatMap { pid_t($0.trimmingCharacters(in: .newlines)) }
        }
        task.cancel()
        _ = try await task.value
        #expect(try kill(#require(command), 0) == -1)
    }

    /// A process that runs out of time gets an interrupt, like a cancelled one: it
    /// can stop the commands that it started. The result tells the timeout, since
    /// the exit code of this shell does not.
    @Test(arguments: [
        ("exec sleep 10", SIGINT),
        ("trap 'kill $!; exit 0' INT; sleep 10 >/dev/null 2>&1 & wait", 0),
    ])
    func timeoutInterruptsTheProcess(script: String, exitCode: Int32) async throws {
        let start = Date()
        let result = try await Self.shell(script, timeout: 0.3)
        #expect(result.exitCode == exitCode)
        #expect(result.timedOut)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    /// A process that ignores the interrupt of its timeout is terminated.
    @Test func timeoutEndsAProcessThatIgnoresTheInterrupt() async throws {
        let start = Date()
        let result = try await Self.shell("trap '' INT; exec sleep 10", timeout: 0.3, grace: 0.3)
        #expect(result.exitCode == SIGTERM)
        #expect(result.timedOut)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    @Test func processThatEndsInTimeIsNoTimeout() async throws {
        let result = try await Self.shell("echo plum", timeout: 10)
        #expect(result.exitCode == 0)
        #expect(result.stdoutText == "plum\n")
        #expect(!result.timedOut)
    }

    private static func shell(
        _ script: String, timeout: TimeInterval, grace: TimeInterval = ProcessRunner.interruptGrace
    ) async throws -> ProcessResult {
        try await ProcessRunner.run(
            executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", script], timeout: timeout, grace: grace
        )
    }
}
