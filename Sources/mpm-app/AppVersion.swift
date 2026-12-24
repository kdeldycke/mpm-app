import Foundation

/// The version of mpm.app.
///
/// The literal is the `[project] version` of `pyproject.toml`. bump-my-version
/// rewrites both in the release and version bump pull requests of repomatic,
/// through an entry of `[tool.bumpversion]`. `tools/package.sh` reads it for
/// the `Info.plist` of the bundle.
enum AppVersion {
    static let current = "0.5.1.dev0"

    /// The copyright notice of mpm.app, which the *About* pane of the Settings
    /// shows. `tools/package.sh` reads it for the `NSHumanReadableCopyright` of
    /// the bundle.
    static let copyright = "© Kevin Deldycke. Licensed under AGPL-3.0-or-later."

    /// The repository of mpm.app.
    private static let repository = "https://github.com/kdeldycke/mpm-app"

    /// Whether `current` names a release, not a development version.
    static var isRelease: Bool {
        !current.contains(".dev")
    }

    /// The sources as of `current`: the tag of a release, or `main` for the
    /// version in development, which has no tag.
    private static var ref: String {
        isRelease ? "v\(current)" : "main"
    }

    /// The repository of the sources of mpm.app.
    static var sourceURL: URL {
        URL(string: repository) ?? URL(fileURLWithPath: "/")
    }

    /// The changelog as of `current`. The documentation does not publish it:
    /// the tag of a release opens it on the section of that release, and `main`
    /// on the section of the version in development.
    static var changelogURL: URL {
        URL(string: "\(repository)/blob/\(ref)/changelog.md") ?? URL(fileURLWithPath: "/")
    }

    /// The license of the sources as of `current`.
    static var licenseURL: URL {
        URL(string: "\(repository)/blob/\(ref)/license") ?? URL(fileURLWithPath: "/")
    }

    /// The GitHub release of `current`, or the list of releases for a
    /// development version, which has none.
    static var releaseURL: URL {
        let path = isRelease ? "releases/tag/v\(current)" : "releases"
        return URL(string: "\(repository)/\(path)") ?? URL(fileURLWithPath: "/")
    }
}
