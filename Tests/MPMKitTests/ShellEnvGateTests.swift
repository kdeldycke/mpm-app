import Foundation
import MPMKit
import Testing

struct ShellEnvGateTests {
    @Test func gateAcceptsTheMinimumAndNewer() {
        #expect(MPMService.supportsShellEnv(version: "8.0.0"))
        #expect(MPMService.supportsShellEnv(version: "8.1.0"))
        #expect(MPMService.supportsShellEnv(version: "10.0.0"))
    }

    @Test func gateRejectsOlderReleases() {
        #expect(!MPMService.supportsShellEnv(version: "7.9.9"))
        #expect(!MPMService.supportsShellEnv(version: "6.5.1"))
    }

    @Test func gateReadsNumericComponentsOnly() {
        #expect(MPMService.supportsShellEnv(version: "8.0.0.dev0"))
        #expect(!MPMService.supportsShellEnv(version: "7"))
    }

    /// An mpm that has not answered counts as the bundled one.
    @Test func gateAcceptsAnUnknownVersion() {
        #expect(MPMService.supportsShellEnv(version: nil))
    }

    /// A check stops on a cancellation during any of its calls of mpm, also
    /// when mpm then exits with code 0. A version call that stops this way
    /// tells nothing of the gate: the next check asks for the version again.
    @Test(.timeLimit(.minutes(1)), arguments: ["--version", "outdated"])
    func stoppedCheckLeavesTheGateToTheNextOne(stoppedCall: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: folder)
        }
        let started = folder.appendingPathComponent("started")
        let answered = folder.appendingPathComponent("answered")
        // A stand-in for mpm: the first of the calls to stop never answers, and
        // each answer to `outdated` leaves its arguments in a file.
        let binary = folder.appendingPathComponent("mpm")
        let script = """
            #!/bin/sh
            case "$*" in *\(stoppedCall)*)
              if [ ! -e '\(started.path)' ]; then
                sleep 10 >/dev/null 2>&1 &
                trap 'kill $!; exit 0' INT
                touch '\(started.path)'
                wait
              fi
            esac
            case "$*" in
              *--version*) echo 'mpm, version 8.3.1' ;;
              *) echo "$*" > '\(answered.path)'; echo '{}' ;;
            esac

            """
        try script.write(to: binary, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)

        let service = MPMService(binary: binary)
        let check = Task {
            try await service.outdated(syncFirst: false)
        }
        while !FileManager.default.fileExists(atPath: started.path) {
            try await Task.sleep(for: .milliseconds(50))
        }
        check.cancel()
        await #expect(throws: CancellationError.self) {
            try await check.value
        }
        _ = try await service.outdated(syncFirst: false)
        #expect(try String(contentsOf: answered, encoding: .utf8).contains("--shell-env"))
    }
}
