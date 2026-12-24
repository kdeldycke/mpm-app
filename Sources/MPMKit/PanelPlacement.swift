import CoreGraphics

/// Where the panel of the menu bar opens: under its icon, in the menu bar that
/// the click on the icon came from.
///
/// macOS places the window of a `MenuBarExtra` from the frame of its status
/// item. With a second display connected, that frame can go stale while the
/// icon stays where it is: the panel then opens to the side of its icon, or on
/// the other display. A click on the icon leaves the pointer on it, so the
/// pointer tells whether the frame is right, and where the icon is when the
/// frame is wrong.
public enum PanelPlacement {
    /// A screen, in the coordinates of `NSScreen`: the origin at the
    /// bottom-left corner of the main screen, with y upward.
    public struct Screen: Equatable, Sendable {
        public var frame: CGRect
        /// The part of the screen that the menu bar and the Dock leave free.
        public var visibleFrame: CGRect
        /// Whether the screen shows a menu bar: each screen does when the
        /// displays have separate Spaces, and the main screen alone otherwise.
        public var hasMenuBar: Bool

        public init(frame: CGRect, visibleFrame: CGRect, hasMenuBar: Bool) {
            self.frame = frame
            self.visibleFrame = visibleFrame
            self.hasMenuBar = hasMenuBar
        }
    }

    /// What the left edge of the panel lines up with.
    public enum Anchor: Equatable, Sendable {
        /// The left edge of the frame of the status item, which holds the
        /// pointer: the frame is right.
        case statusItem
        /// The pointer, less the distance from the left edge of the icon to
        /// the click.
        case click
        /// The pointer, less half the width of the icon.
        case pointer
    }

    /// The frame of the panel under its icon, and what it lines up with.
    public struct Placement: Equatable, Sendable {
        public let frame: CGRect
        public let anchor: Anchor

        public init(frame: CGRect, anchor: Anchor) {
            self.frame = frame
            self.anchor = anchor
        }
    }

    /// Space between the bottom of the menu bar and the top of the panel, as
    /// macOS leaves it under a status item whose frame is right.
    public static let gap: CGFloat = 2

    /// Slack around the frame of the status item, for a pointer on its edge.
    static let tolerance: CGFloat = 1

    /// The place of the panel under its icon, or nil when the pointer is in no
    /// menu bar: the panel then opened in another way than a click on its
    /// icon, and keeps the place that macOS gave it.
    ///
    /// - Parameters:
    ///   - panel: The frame of the panel, for its size.
    ///   - statusItem: The frame of the status item, as AppKit reports it.
    ///   - pointer: The pointer when the panel opened.
    ///   - clickOffset: The distance from the left edge of the status item to
    ///     the click that opened the panel, as the event of the click reports
    ///     it. A distance wider than the status item is wrong too.
    ///   - screens: The screens of the Mac.
    ///   - menuBarHeight: The height of the menu bar, for a screen whose
    ///     visible frame leaves no room for it, as when the menu bar hides.
    public static func placement(
        panel: CGRect,
        statusItem: CGRect?,
        pointer: CGPoint,
        clickOffset: CGFloat?,
        screens: [Screen],
        menuBarHeight: CGFloat
    ) -> Placement? {
        guard let screen = screens.first(where: { $0.hasMenuBar && holds($0.frame, pointer) }) else {
            return nil
        }
        let menuBarBottom = screen.visibleFrame.maxY < screen.frame.maxY
            ? screen.visibleFrame.maxY
            : screen.frame.maxY - menuBarHeight
        guard pointer.y >= menuBarBottom else {
            return nil
        }
        let left: CGFloat
        let anchor: Anchor
        if let item = statusItem,
           item.minX - tolerance <= pointer.x, pointer.x <= item.maxX + tolerance,
           item.maxY > menuBarBottom, item.minY < screen.frame.maxY
        {
            left = item.minX
            anchor = .statusItem
        } else if let offset = clickOffset, let width = statusItem?.width, offset >= 0, offset <= width {
            left = pointer.x - offset
            anchor = .click
        } else {
            left = pointer.x - (statusItem?.width ?? 0) / 2
            anchor = .pointer
        }
        let visible = screen.visibleFrame
        // A panel wider than the screen keeps its left edge on the screen.
        let x = max(visible.minX, min(left, visible.maxX - panel.width))
        let top = menuBarBottom - gap
        return Placement(
            frame: CGRect(x: x, y: top - panel.height, width: panel.width, height: panel.height),
            anchor: anchor
        )
    }

    /// Whether the frame of a screen holds the pointer. The top edge counts,
    /// since the pointer reaches it in the menu bar, and the right edge belongs
    /// to the screen beside it.
    static func holds(_ frame: CGRect, _ point: CGPoint) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y > frame.minY && point.y <= frame.maxY
    }
}
