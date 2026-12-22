import Foundation

/// When the app turns *Launch at login* on by itself.
///
/// The app starts at login by default: it registers itself as a login item at
/// its first launch from an Applications folder. A copy that runs from the disk
/// image, from the random path of App Translocation or from `swift run` is not
/// installed yet, so the default waits for a later launch. A key records that
/// the default applied, so a user who turns the switch off keeps it off.
public enum LaunchAtLoginDefault {
    /// Whether the app registers itself as a login item at this launch.
    ///
    /// - Parameters:
    ///   - applied: Whether an earlier launch applied the default.
    ///   - bundlePath: The path of the running bundle.
    ///   - home: The home folder of the user.
    public static func shouldApply(applied: Bool, bundlePath: String, home: String) -> Bool {
        !applied && isInstalled(bundlePath: bundlePath, home: home)
    }

    /// Whether the bundle sits in the Applications folder of the system or of
    /// the user.
    public static func isInstalled(bundlePath: String, home: String) -> Bool {
        ["/Applications/", "\(home)/Applications/"].contains { bundlePath.hasPrefix($0) }
    }
}
