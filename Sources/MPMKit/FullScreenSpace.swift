/// Reads whether a display shows the Space of an app in full screen, from the
/// list of the Spaces of each display that the window server keeps.
public enum FullScreenSpace {
    /// The `type` of the Space of an app in full screen, and of two apps in
    /// Split View.
    static let fullScreenType = 4

    /// The identifier of the one list of a Mac whose displays share their
    /// Spaces, as when *Displays have separate Spaces* is off.
    static let sharedDisplay = "Main"

    /// - Parameters:
    ///   - display: The UUID of a display.
    ///   - displays: One dictionary per display, as the window server reports
    ///     them: its `Display Identifier`, and its `Current Space` with a
    ///     `type`.
    /// - Returns: Whether the display shows a full-screen Space. False when the
    ///   list does not name it.
    public static func isShown(on display: String, in displays: [[String: Any]]) -> Bool {
        let list =
            displays.first { $0["Display Identifier"] as? String == display }
            ?? displays.first { $0["Display Identifier"] as? String == sharedDisplay }
        let space = list?["Current Space"] as? [String: Any]
        return space?["type"] as? Int == fullScreenType
    }
}
