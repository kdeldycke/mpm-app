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
///
/// A tap of a finger on the icon leaves the pointer where it was, so the panel
/// has no click to go by. macOS then places the panel from a frame of the
/// status item that is about to move, and leaves the panel there when the
/// frame settles under the icon: the panel follows that frame instead.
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

    /// What tells where the left edge of the icon is.
    public enum Anchor: Equatable, Sendable {
        /// The frame of the status item. After a click, the frame holds the
        /// pointer, so it is right. After a tap, nothing else tells where the
        /// icon is.
        case statusItem
        /// The pointer, less the distance from the left edge of the icon to
        /// the click.
        case click
        /// The pointer, less half the width of the icon.
        case pointer
    }

    /// The frame of the panel under its icon, and what tells where the icon
    /// is.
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

    /// The place of the panel under its icon after a click on it, or nil when
    /// the pointer is in no menu bar: the panel then opened in another way than
    /// a click on its icon.
    ///
    /// Only a click tells where the icon is. A tap of a finger leaves the
    /// pointer where it was, which can be over another icon of the menu bar.
    /// After an opening that is no click, take `underStatusItem`.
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
        let menuBarBottom = menuBarBottom(of: screen, menuBarHeight: menuBarHeight)
        guard pointer.y >= menuBarBottom else {
            return nil
        }
        let iconWidth = statusItem?.width ?? 0
        let left: CGFloat
        let anchor: Anchor
        if let item = statusItem,
            item.minX - tolerance <= pointer.x, pointer.x <= item.maxX + tolerance,
            item.maxY > menuBarBottom, item.minY < screen.frame.maxY
        {
            left = item.minX
            anchor = .statusItem
        } else if let offset = clickOffset, statusItem != nil, offset >= 0, offset <= iconWidth {
            left = pointer.x - offset
            anchor = .click
        } else {
            left = pointer.x - iconWidth / 2
            anchor = .pointer
        }
        return Placement(
            frame: frame(of: panel, left: left, iconWidth: iconWidth, on: screen, menuBarBottom: menuBarBottom),
            anchor: anchor
        )
    }

    /// The place of the panel under the frame of its status item, or nil when
    /// that frame is in no menu bar of the screen of the panel. A frame in the
    /// menu bar of another screen does not move the panel there: macOS moves
    /// the status item to the menu bar of the other display while the panel
    /// closes.
    ///
    /// - Parameters:
    ///   - panel: The frame of the panel, for its size and its screen.
    ///   - statusItem: The frame of the status item, as AppKit reports it.
    ///   - screens: The screens of the Mac.
    ///   - menuBarHeight: The height of the menu bar, for a screen whose
    ///     visible frame leaves no room for it, as when the menu bar hides.
    public static func underStatusItem(
        panel: CGRect,
        statusItem: CGRect,
        screens: [Screen],
        menuBarHeight: CGFloat
    ) -> Placement? {
        let top = CGPoint(x: panel.midX, y: panel.maxY)
        guard let screen = screens.first(where: { $0.hasMenuBar && holds($0.frame, top) }) else {
            return nil
        }
        let menuBarBottom = menuBarBottom(of: screen, menuBarHeight: menuBarHeight)
        guard statusItem.maxY > menuBarBottom, statusItem.minY < screen.frame.maxY,
            screen.frame.minX <= statusItem.midX, statusItem.midX < screen.frame.maxX
        else {
            return nil
        }
        return Placement(
            frame: frame(
                of: panel, left: statusItem.minX, iconWidth: statusItem.width, on: screen, menuBarBottom: menuBarBottom
            ),
            anchor: .statusItem
        )
    }

    /// The bottom of the menu bar of a screen.
    static func menuBarBottom(of screen: Screen, menuBarHeight: CGFloat) -> CGFloat {
        screen.visibleFrame.maxY < screen.frame.maxY ? screen.visibleFrame.maxY : screen.frame.maxY - menuBarHeight
    }

    /// The frame of the panel under the menu bar, with its left edge on the
    /// left edge of its icon, at `left`. A panel that has no room there takes
    /// the right edge of the icon with its own right edge, where macOS 26 puts
    /// the window of a `MenuBarExtra` too.
    static func frame(
        of panel: CGRect, left: CGFloat, iconWidth: CGFloat, on screen: Screen, menuBarBottom: CGFloat
    ) -> CGRect {
        let visible = screen.visibleFrame
        let fits = left + panel.width <= visible.maxX
        let aligned = fits ? left : left + iconWidth - panel.width
        // With no room on either side, the panel stays on the screen. A panel
        // wider than the screen keeps its left edge on it.
        let x = max(visible.minX, min(aligned, visible.maxX - panel.width))
        let top = menuBarBottom - gap
        return CGRect(x: x, y: top - panel.height, width: panel.width, height: panel.height)
    }

    /// Whether the frame of a screen holds the pointer. The top edge counts,
    /// since the pointer reaches it in the menu bar, and the right edge belongs
    /// to the screen beside it.
    static func holds(_ frame: CGRect, _ point: CGPoint) -> Bool {
        point.x >= frame.minX && point.x < frame.maxX && point.y > frame.minY && point.y <= frame.maxY
    }
}
