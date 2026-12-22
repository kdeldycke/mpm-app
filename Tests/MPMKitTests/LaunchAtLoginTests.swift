import MPMKit
import Testing

/// The app turns *Launch at login* on once, from an installed copy only.
struct LaunchAtLoginTests {
    static let home = "/Users/ada"

    @Test(arguments: [
        ("/Applications/mpm.app", true),
        ("/Users/ada/Applications/mpm.app", true),
        // The disk image, before the copy to the Applications folder.
        ("/Volumes/mpm 0.3.1/mpm.app", false),
        // App Translocation runs a quarantined copy from a random read-only path.
        ("/private/var/folders/kq/x7_1/T/AppTranslocation/2B1E/d/mpm.app", false),
        // `swift run` runs the bare executable of the build folder.
        ("/Users/ada/code/mpm-app/.build/debug", false),
        // A folder whose name only starts like the Applications folder.
        ("/ApplicationsArchive/mpm.app", false),
    ])
    func appliesFromAnInstalledCopy(bundlePath: String, expected: Bool) {
        #expect(LaunchAtLoginDefault.shouldApply(applied: false, bundlePath: bundlePath, home: Self.home) == expected)
    }

    @Test func appliesOnce() {
        #expect(!LaunchAtLoginDefault.shouldApply(applied: true, bundlePath: "/Applications/mpm.app", home: Self.home))
    }
}
