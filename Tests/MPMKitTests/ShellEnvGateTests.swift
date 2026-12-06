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
}
