import Foundation

/// The checkout of the repository, for the tests that read its files.
enum Repository {
    /// The root of the repository, two folders above the folder of this file.
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}
