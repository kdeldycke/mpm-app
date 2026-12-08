import Foundation
import Testing

/// The version of the app sources follows the `[project] version` of
/// `pyproject.toml`: bump-my-version rewrites both in the release and version
/// bump pull requests of repomatic, and an edit by hand must change both too.
struct AppVersionTests {
    /// The root of the repository, two folders above the folder of this file.
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    /// The first capture group of `pattern` in a file of the repository.
    private static func firstCapture(_ pattern: String, in path: String) throws -> String? {
        let text = try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
        let regex = try NSRegularExpression(pattern: pattern, options: .anchorsMatchLines)
        guard
            let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
            let range = Range(match.range(at: 1), in: text)
        else {
            return nil
        }
        return String(text[range])
    }

    @Test func sourceVersionIsTheProjectVersion() throws {
        let project = try Self.firstCapture(#"^version = "([^"]+)"$"#, in: "pyproject.toml")
        let source = try Self.firstCapture(
            #"static let current = "([^"]+)""#,
            in: "Sources/mpm-app/AppVersion.swift"
        )
        #expect(project != nil)
        #expect(source == project)
    }
}
