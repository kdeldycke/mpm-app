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
}
