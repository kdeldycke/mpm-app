import Foundation
import MPMKit

/// `mpm-app --status`: a diagnostics mode sharing the app's code paths,
/// scriptable from the terminal (pattern borrowed from CursorBar).
enum StatusCommand {
    static func run() {
        let group = DispatchGroup()
        group.enter()
        Task {
            defer {
                group.leave()
            }
            await printStatus()
        }
        group.wait()
    }

    private static func printStatus() async {
        print("app version: \(AppVersion.current)")
        guard let binary = MPMBinary.locate() else {
            print("mpm binary : not found (run tools/vendor_mpm.py or set \(MPMBinary.overrideVariable))")
            return
        }
        print("mpm binary : \(binary.path)")

        let service = MPMService(binary: binary)
        do {
            let version = try await service.version()
            print("mpm version: \(version)")
        } catch {
            print("mpm version: FAILED (\(error.localizedDescription))")
        }

        print("PATH       : \(PathResolver.resolvedPATH())")

        // End-to-end probe: real subprocess, real JSON, real models.
        do {
            let inventory = try await service.managers()
            let available = inventory.filter(\.available)
            print("managers   : \(available.count) available of \(inventory.count) supported")
            for manager in available {
                print("             \(manager.id) \(manager.version ?? "") (\(manager.cliPath ?? "?"))")
            }
        } catch {
            print("managers   : FAILED (\(error.localizedDescription))")
        }
    }
}
