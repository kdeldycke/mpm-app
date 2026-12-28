import Foundation

/// Splits a version pair the way mpm's bar plugin draws it: the common prefix
/// in gray, then the part that differs, in red for the installed version and in
/// green for the latest one.
///
/// Ports `common_prefix_length` from mpm's `version.py` and `elide_versions`
/// from its `bar_plugin_renderer.py`, both at `v8.3.1`. The test suite runs
/// mpm's own `tests/version-diff-cases.json` corpus against this port, so a
/// split that changes there has to change here too.
public enum VersionDiff {
    /// Widest a version renders before `elide(_:_:width:)` shortens it, in
    /// characters: the default of the plugin's `VAR_MAX_VERSION_WIDTH`.
    public static let maxWidth = 18

    /// Marker for the characters that `elide(_:_:width:)` removes. It is one
    /// character wide in a monospace font, so the table loses one column only.
    public static let ellipsis = "…"

    /// Length of the leading run that both versions share, snapped back to a
    /// token boundary.
    ///
    /// A divergence inside a token takes the whole token and the separator
    /// before it: `1.2.63` and `1.2.65` share `1.2`. The split does not snap
    /// when the divergence already sits on a boundary: `14ubuntu6` and
    /// `14ubuntu6.1` share `14ubuntu6`.
    public static func commonPrefixLength(_ old: String, _ new: String) -> Int {
        let old = Array(old)
        let new = Array(new)
        var common = 0
        while common < old.count, common < new.count, old[common] == new[common] {
            common += 1
        }
        let divergesMidToken =
            (common < old.count && isAlphanumeric(old[common]))
            || (common < new.count && isAlphanumeric(new[common]))
        if common == 0 || common >= max(old.count, new.count) || !divergesMidToken {
            return common
        }
        var snap = common
        // Walk back past the partial token, then past the separator itself.
        while snap > 0, isAlphanumeric(old[snap - 1]) {
            snap -= 1
        }
        while snap > 0, !isAlphanumeric(old[snap - 1]) {
            snap -= 1
        }
        return snap
    }

    /// The gray prefix and the two colored suffixes of a version pair.
    public static func split(_ old: String, _ new: String) -> (prefix: String, oldSuffix: String, newSuffix: String) {
        let common = commonPrefixLength(old, new)
        return (String(old.prefix(common)), String(old.dropFirst(common)), String(new.dropFirst(common)))
    }

    /// Shortens both versions to `width` characters and keeps them different.
    ///
    /// The end of a version goes first: it holds what nobody reads, like a
    /// commit hash or Homebrew's `version,revision` pair. When cutting the end
    /// makes both versions equal, the common start goes instead, and the `…`
    /// lands on the boundary that `commonPrefixLength(_:_:)` reports. A `width`
    /// below `2` leaves no room for the marker and one character, and means no
    /// limit.
    public static func elide(_ old: String, _ new: String, width: Int = maxWidth) -> (old: String, new: String) {
        guard width > 1, max(old.count, new.count) > width else {
            return (old, new)
        }
        let budget = width - ellipsis.count
        let cutTail = [old, new].map { version in
            version.count <= width ? version : String(version.prefix(budget)) + ellipsis
        }
        if cutTail[0] != cutTail[1] {
            return (cutTail[0], cutTail[1])
        }
        let common = commonPrefixLength(old, new)
        let elided = [old, new].map { version in
            let suffix = String(version.dropFirst(common))
            let head = budget - suffix.count
            if head > 0 {
                return String(version.prefix(head)) + ellipsis + suffix
            }
            // No part of the common start fits: keep the end, where the two
            // versions differ.
            return ellipsis + String(version.suffix(budget))
        }
        return (elided[0], elided[1])
    }

    /// Python's `str.isalnum()` for one character.
    private static func isAlphanumeric(_ character: Character) -> Bool {
        character.isLetter || character.isNumber
    }
}
