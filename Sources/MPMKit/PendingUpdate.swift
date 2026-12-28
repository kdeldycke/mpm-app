import Foundation

/// The update of mpm.app that the panel offers, until the user acts on it.
///
/// Sparkle opens its alert only when the alert can open in front of the other
/// windows. After *Remind Me Later*, Sparkle shows the update again at its next
/// scheduled check only, a day later. The panel offers the update in between:
/// from the check that finds it, until the user installs or skips it, or until a
/// later check finds no update. With automatic downloads on, Sparkle installs the
/// update when the app quits, so the panel offers it only when Sparkle reminds
/// the user of it. The app saves the update in its defaults, so that the offer
/// stays after a relaunch.
public struct PendingUpdate: Equatable, Sendable {
    /// The version that the panel names, like `0.3.3`.
    public let version: String
    /// The build that Sparkle compares with the build of the running app.
    public let build: String

    public init(version: String, build: String) {
        self.version = version
        self.build = build
    }

    /// What Sparkle reports about an update.
    public enum Event: Sendable {
        /// A check found the update.
        case found(PendingUpdate, automaticDownloads: Bool)
        /// Sparkle reminds the user of the update, and cannot open its alert in
        /// front of the other windows.
        case reminded(PendingUpdate)
        /// The user closed the alert of the update with *Remind Me Later*, or
        /// with the close button of its window.
        case dismissed(PendingUpdate)
        /// The user chose to install the update.
        case installing
        /// The user chose to skip the update.
        case skipped
        /// A check found no update. A check never finds a skipped update.
        case notFound
    }

    /// The update that the panel offers after `event`.
    public static func offered(after event: Event) -> PendingUpdate? {
        switch event {
        case .found(let update, let automaticDownloads):
            return automaticDownloads ? nil : update
        case .reminded(let update), .dismissed(let update):
            return update
        case .installing, .skipped, .notFound:
            return nil
        }
    }

    /// The update that an earlier launch saved, while it is newer than the
    /// running app. An update installed in another way, like with Homebrew,
    /// ends the offer.
    ///
    /// - Parameters:
    ///   - saved: The update that the defaults hold.
    ///   - runningBuild: The build of the running app.
    ///   - isNewer: Whether a build is newer than another, as Sparkle compares
    ///     them.
    public static func restored(
        _ saved: PendingUpdate?,
        runningBuild: String,
        isNewer: (String, String) -> Bool
    ) -> PendingUpdate? {
        guard let saved, isNewer(saved.build, runningBuild) else {
            return nil
        }
        return saved
    }

    /// The form in which the defaults hold the update.
    public var dictionary: [String: String] {
        ["version": version, "build": build]
    }

    /// Reads the form in which the defaults hold the update.
    public init?(dictionary: [String: Any]) {
        guard let version = dictionary["version"] as? String,
            let build = dictionary["build"] as? String
        else {
            return nil
        }
        self.init(version: version, build: build)
    }
}
