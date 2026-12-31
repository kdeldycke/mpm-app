import Foundation

/// Outcome of a completed subprocess.
public struct ProcessResult: Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data

    public var stdoutText: String {
        String(decoding: stdout, as: UTF8.self)
    }

    public var stderrText: String {
        String(decoding: stderr, as: UTF8.self)
    }
}

/// One line of live subprocess output.
public struct OutputLine: Equatable, Sendable {
    public let text: String
    public let isStderr: Bool

    public init(text: String, isStderr: Bool) {
        self.text = text
        self.isStderr = isStderr
    }
}

public enum ProcessRunnerError: Error, LocalizedError {
    case launchFailed(String)
    case exited(code: Int32)

    public var errorDescription: String? {
        switch self {
        case .launchFailed(let message):
            return "Could not launch process: \(message)"
        case .exited(let code):
            return "Process exited with code \(code)."
        }
    }
}

/// Thin `Process` wrapper.
///
/// Both pipes are drained concurrently while the process runs: waiting for
/// exit before reading deadlocks once a pipe buffer fills up (64 KiB), which
/// large `mpm` JSON payloads will do.
///
/// A call ends at the end of both pipes, not at the exit of the process. A
/// process that prints one line and exits at once, like `mpm --version`, can
/// exit while the reader of its pipe still holds that line: a result made at
/// the exit then misses the line.
public enum ProcessRunner {
    /// Runs to completion and returns the captured output.
    ///
    /// `timeout` terminates (SIGTERM) the process when exceeded; the result
    /// then carries the corresponding non-zero exit code. Cancelling the calling
    /// task interrupts the process: see `interrupt(_:)`.
    public static func run(
        executable: URL,
        arguments: [String],
        environment: [String: String]? = nil,
        timeout: TimeInterval? = nil
    ) async throws -> ProcessResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        if let environment {
            process.environment = environment
        }
        process.standardInput = FileHandle.nullDevice
        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let collector = DataCollector()
        let drained = DispatchGroup()
        drain(outPipe, leaving: drained) { collector.append($0, isStderr: false) }
        drain(errPipe, leaving: drained) { collector.append($0, isStderr: true) }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<ProcessResult, Error>) in
                process.terminationHandler = { finished in
                    let exitCode = finished.terminationStatus
                    drained.notify(queue: .global()) {
                        continuation.resume(
                            returning: ProcessResult(
                                exitCode: exitCode,
                                stdout: collector.stdoutData,
                                stderr: collector.stderrData
                            )
                        )
                    }
                }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: ProcessRunnerError.launchFailed(error.localizedDescription))
                    return
                }
                // A cancellation that comes before the start finds no process
                // to interrupt: the process stops here instead.
                if Task.isCancelled {
                    interrupt(process)
                }
                if let timeout {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                        if process.isRunning {
                            process.terminate()
                        }
                    }
                }
            }
        } onCancel: {
            interrupt(process)
        }
    }

    /// Stops a process like Ctrl+C does in a terminal. mpm runs the command of
    /// each manager in a session of its own, which no signal to mpm reaches: it
    /// stops these commands on SIGINT, where SIGTERM ends mpm alone and leaves
    /// them running.
    private static func interrupt(_ process: Process) {
        if process.isRunning {
            process.interrupt()
        }
    }

    /// Runs while yielding output line by line, stdout and stderr interleaved
    /// in arrival order. Finishes with `ProcessRunnerError.exited` on non-zero
    /// exit. Cancelling the consuming task terminates the process.
    public static func stream(
        executable: URL,
        arguments: [String],
        environment: [String: String]? = nil
    ) -> AsyncThrowingStream<OutputLine, Error> {
        AsyncThrowingStream<OutputLine, Error> { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            if let environment {
                process.environment = environment
            }
            process.standardInput = FileHandle.nullDevice
            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            let outSplitter = LineSplitter { line in
                continuation.yield(OutputLine(text: line, isStderr: false))
            }
            let errSplitter = LineSplitter { line in
                continuation.yield(OutputLine(text: line, isStderr: true))
            }
            let drained = DispatchGroup()
            drain(outPipe, leaving: drained) { outSplitter.feed($0) }
            drain(errPipe, leaving: drained) { errSplitter.feed($0) }

            process.terminationHandler = { finished in
                let exitCode = finished.terminationStatus
                drained.notify(queue: .global()) {
                    outSplitter.finish()
                    errSplitter.finish()
                    if exitCode == 0 {
                        continuation.finish()
                    } else {
                        continuation.finish(throwing: ProcessRunnerError.exited(code: exitCode))
                    }
                }
            }
            continuation.onTermination = { _ in
                if process.isRunning {
                    process.terminate()
                }
            }
            do {
                try process.run()
            } catch {
                process.terminationHandler = nil
                continuation.finish(throwing: ProcessRunnerError.launchFailed(error.localizedDescription))
            }
        }
    }

    /// Hands each chunk of `pipe` to `onChunk` as it comes, and leaves `group`
    /// at the end of the pipe, once its last chunk went through `onChunk`.
    private static func drain(
        _ pipe: Pipe,
        leaving group: DispatchGroup,
        onChunk: @escaping @Sendable (Data) -> Void
    ) {
        group.enter()
        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                group.leave()
            } else {
                onChunk(chunk)
            }
        }
    }
}

/// Lock-guarded accumulation buffers shared between pipe-reader callbacks.
private final class DataCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var stdout = Data()
    private var stderr = Data()

    func append(_ chunk: Data, isStderr: Bool) {
        lock.lock()
        defer {
            lock.unlock()
        }
        if isStderr {
            stderr.append(chunk)
        } else {
            stdout.append(chunk)
        }
    }

    var stdoutData: Data {
        lock.lock()
        defer {
            lock.unlock()
        }
        return stdout
    }

    var stderrData: Data {
        lock.lock()
        defer {
            lock.unlock()
        }
        return stderr
    }
}

/// Splits a byte stream on newlines, emitting complete lines as they form.
private final class LineSplitter: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()
    private var finished = false
    private let emit: (String) -> Void

    init(emit: @escaping (String) -> Void) {
        self.emit = emit
    }

    func feed(_ chunk: Data) {
        lock.lock()
        defer {
            lock.unlock()
        }
        guard !finished else {
            return
        }
        buffer.append(chunk)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            emit(String(decoding: line, as: UTF8.self))
            buffer.removeSubrange(buffer.startIndex...newline)
        }
    }

    func finish() {
        lock.lock()
        defer {
            lock.unlock()
        }
        guard !finished else {
            return
        }
        finished = true
        if !buffer.isEmpty {
            emit(String(decoding: buffer, as: UTF8.self))
            buffer.removeAll()
        }
    }
}
