import Foundation
import MPMKit
import Testing

struct ProcessRunnerTests {
    private static let sleep = URL(fileURLWithPath: "/bin/sleep")

    /// A run cancelled while its process runs terminates the process: the
    /// call returns long before the process would end.
    @Test func cancellationTerminatesTheProcess() async throws {
        let start = Date()
        let task = Task {
            try await ProcessRunner.run(executable: Self.sleep, arguments: ["10"])
        }
        try await Task.sleep(nanoseconds: 300_000_000)
        task.cancel()
        let result = try await task.value
        #expect(result.exitCode == SIGTERM)
        #expect(Date().timeIntervalSince(start) < 5)
    }

    /// A run in a task cancelled before its process starts terminates the
    /// process as soon as it starts.
    @Test func cancellationBeforeTheStartTerminatesTheProcess() async throws {
        let start = Date()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await ProcessRunner.run(executable: Self.sleep, arguments: ["10"])
        }
        let result = try await task.value
        #expect(result.exitCode == SIGTERM)
        #expect(Date().timeIntervalSince(start) < 5)
    }
}
