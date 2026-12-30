import CoreGraphics
import MPMKit
import Testing

/// The place of the panel under its icon, on a built-in screen with a menu bar
/// of 45 points and an external screen above it, without a menu bar.
struct PanelPlacementTests {
    private static let builtIn = PanelPlacement.Screen(
        frame: CGRect(x: 0, y: 0, width: 1736, height: 1133),
        visibleFrame: CGRect(x: 0, y: 0, width: 1736, height: 1088),
        hasMenuBar: true
    )
    private static let external = PanelPlacement.Screen(
        frame: CGRect(x: 123, y: 1133, width: 2880, height: 1620),
        visibleFrame: CGRect(x: 123, y: 1133, width: 2880, height: 1620),
        hasMenuBar: false
    )
    private static let screens = [builtIn, external]

    /// The panel where macOS put it: 216 points to the right of its icon.
    private static let panel = CGRect(x: 583, y: 406, width: 400, height: 680)
    /// The icon, from x 365 to 422 in the menu bar of the built-in screen.
    private static let icon = CGRect(x: 365, y: 1088, width: 57, height: 45)
    /// A click on the icon, 35 points from its left edge.
    private static let click = CGPoint(x: 400, y: 1110)

    /// The top of the panel: the bottom of the menu bar, less the gap.
    private static let top = CGFloat(1088) - PanelPlacement.gap

    private static func placement(
        statusItem: CGRect?,
        pointer: CGPoint = click,
        clickOffset: CGFloat? = nil,
        screens: [PanelPlacement.Screen] = screens,
        menuBarHeight: CGFloat = 24
    ) -> PanelPlacement.Placement? {
        PanelPlacement.placement(
            panel: panel,
            statusItem: statusItem,
            pointer: pointer,
            clickOffset: clickOffset,
            screens: screens,
            menuBarHeight: menuBarHeight
        )
    }

    @Test func statusItemThatHoldsThePointerIsRight() {
        let placement = Self.placement(statusItem: Self.icon, clickOffset: 35)
        #expect(placement?.anchor == .statusItem)
        #expect(placement?.frame == CGRect(x: 365, y: Self.top - 680, width: 400, height: 680))
    }

    /// The frame of the status item went stale to the side of the icon, while
    /// the event of the click still knows where in the icon it landed.
    @Test func staleStatusItemBesideTheIconTakesTheClick() {
        let stale = Self.icon.offsetBy(dx: 218, dy: 0)
        let placement = Self.placement(statusItem: stale, clickOffset: 35)
        #expect(placement?.anchor == .click)
        #expect(placement?.frame.minX == 365)
        #expect(placement?.frame.maxY == Self.top)
    }

    /// The frame of the status item went stale on the external screen: the
    /// panel comes back to the menu bar of the built-in screen.
    @Test func staleStatusItemOnTheOtherScreenTakesThePointer() {
        let stale = CGRect(x: 1600, y: 2731, width: 57, height: 22)
        let placement = Self.placement(statusItem: stale)
        #expect(placement?.anchor == .pointer)
        #expect(placement?.frame == CGRect(x: 400 - 28.5, y: Self.top - 680, width: 400, height: 680))
    }

    /// An offset measured from the stale frame lands outside the icon, and
    /// tells nothing.
    @Test func clickOffsetOutsideTheStatusItemIsIgnored() {
        let stale = Self.icon.offsetBy(dx: 218, dy: 0)
        let placement = Self.placement(statusItem: stale, clickOffset: 400 - stale.minX)
        #expect(placement?.anchor == .pointer)
    }

    @Test func noStatusItemTakesThePointer() {
        let placement = Self.placement(statusItem: nil, clickOffset: 35)
        #expect(placement?.anchor == .pointer)
        #expect(placement?.frame.minX == 400)
    }

    /// A pointer out of every menu bar did not open the panel with a click:
    /// the panel keeps the place that macOS gave it.
    @Test(arguments: [
        CGPoint(x: 400, y: 700),
        CGPoint(x: 400, y: 1087),
        // The top of the external screen, which shows no menu bar.
        CGPoint(x: 1000, y: 2750),
        CGPoint(x: -10, y: 1110),
    ])
    func pointerOutOfTheMenuBarKeepsThePlaceOfMacOS(pointer: CGPoint) {
        #expect(Self.placement(statusItem: Self.icon, pointer: pointer) == nil)
    }

    /// The pointer reaches the top edge of the screen in the menu bar.
    @Test func pointerOnTheTopEdgeIsInTheMenuBar() {
        let pointer = CGPoint(x: 400, y: 1133)
        #expect(Self.placement(statusItem: Self.icon, pointer: pointer)?.anchor == .statusItem)
    }

    /// An icon near the right edge of the screen leaves the panel no room on
    /// its right: the panel takes the right edge of the icon, whatever tells
    /// where the icon is.
    @Test(
        arguments: [
            (CGRect(x: 1700, y: 1088, width: 30, height: 45), nil, PanelPlacement.Anchor.statusItem, 1730),
            (CGRect(x: 1300, y: 1088, width: 30, height: 45), 10, .click, 1730),
            (CGRect(x: 1300, y: 1088, width: 30, height: 45), nil, .pointer, 1725),
        ] as [(CGRect, CGFloat?, PanelPlacement.Anchor, CGFloat)])
    func panelWithoutRoomTakesTheRightEdgeOfTheIcon(
        statusItem: CGRect, clickOffset: CGFloat?, anchor: PanelPlacement.Anchor, right: CGFloat
    ) {
        let placement = Self.placement(
            statusItem: statusItem, pointer: CGPoint(x: 1710, y: 1110), clickOffset: clickOffset
        )
        #expect(placement?.anchor == anchor)
        #expect(placement?.frame.maxX == right)
    }

    /// A pointer on the right edge of the screen, taken for the middle of the
    /// icon, puts the icon half out of the screen: the panel stays on it.
    @Test func panelStaysOnTheScreen() {
        let stale = Self.icon.offsetBy(dx: 218, dy: 0)
        let placement = Self.placement(statusItem: stale, pointer: CGPoint(x: 1735, y: 1110))
        #expect(placement?.anchor == .pointer)
        #expect(placement?.frame.maxX == 1736)
    }

    /// A screen with no room for the panel on either side of the icon.
    @Test func panelWithoutRoomOnEitherSideStaysOnTheScreen() {
        let screen = PanelPlacement.Screen(
            frame: CGRect(x: 0, y: 0, width: 500, height: 1133),
            visibleFrame: CGRect(x: 0, y: 0, width: 500, height: 1088),
            hasMenuBar: true
        )
        let icon = CGRect(x: 200, y: 1088, width: 57, height: 45)
        let placement = Self.placement(statusItem: icon, pointer: CGPoint(x: 210, y: 1110), screens: [screen])
        #expect(placement?.frame.minX == 0)
    }

    /// A menu bar that hides leaves the whole screen visible: its height
    /// comes from the menu bar itself.
    @Test func menuBarThatHidesTakesItsHeight() {
        let screen = PanelPlacement.Screen(
            frame: Self.builtIn.frame, visibleFrame: Self.builtIn.frame, hasMenuBar: true
        )
        let placement = Self.placement(
            statusItem: Self.icon, pointer: CGPoint(x: 400, y: 1120), screens: [screen], menuBarHeight: 24
        )
        #expect(placement?.frame.maxY == 1133 - 24 - PanelPlacement.gap)
    }

    /// After a tap of a finger, the frame of the status item settles under the
    /// icon: the panel moves under it.
    @Test func panelFollowsTheStatusItemThatSettles() {
        let placement = PanelPlacement.underStatusItem(
            panel: Self.panel, statusItem: Self.icon, screens: Self.screens, menuBarHeight: 24
        )
        #expect(placement?.anchor == .statusItem)
        #expect(placement?.frame == CGRect(x: 365, y: Self.top - 680, width: 400, height: 680))
    }

    /// The desktop capture of the docs, on a screen of 1600 by 1200 points:
    /// macOS 26 opened a panel of 412 points at x 950, its right edge on the
    /// one of the icon. The panel must not move from there.
    @Test func panelWithoutRoomKeepsThePlaceOfMacOS26() {
        let screen = PanelPlacement.Screen(
            frame: CGRect(x: 0, y: 0, width: 1600, height: 1200),
            visibleFrame: CGRect(x: 0, y: 0, width: 1600, height: 1169),
            hasMenuBar: true
        )
        let placement = PanelPlacement.underStatusItem(
            panel: CGRect(x: 950, y: 805, width: 412, height: 363),
            statusItem: CGRect(x: 1305, y: 1170, width: 57, height: 30),
            screens: [screen],
            menuBarHeight: 24
        )
        #expect(placement?.frame.minX == 950)
    }

    /// A frame of the status item 30 points tall, as macOS gives it for a
    /// moment, still sits in the menu bar.
    @Test func statusItemOfAnotherHeightIsInTheMenuBar() {
        let icon = CGRect(x: 365, y: 1103, width: 57, height: 30)
        let placement = PanelPlacement.underStatusItem(
            panel: Self.panel, statusItem: icon, screens: Self.screens, menuBarHeight: 24
        )
        #expect(placement?.frame.minX == 365)
    }

    /// The panel does not follow a status item out of the menu bar of its
    /// screen: to the menu bar of the external screen, or below a menu bar.
    @Test(arguments: [
        CGRect(x: 1600, y: 2708, width: 57, height: 45),
        CGRect(x: 365, y: 700, width: 57, height: 45),
        CGRect(x: 1800, y: 1088, width: 57, height: 45),
    ])
    func panelStaysOffAStatusItemOutOfItsMenuBar(statusItem: CGRect) {
        let screens = [
            Self.builtIn,
            PanelPlacement.Screen(
                frame: Self.external.frame, visibleFrame: Self.external.visibleFrame.insetBy(dx: 0, dy: 15),
                hasMenuBar: true
            ),
        ]
        #expect(
            PanelPlacement.underStatusItem(
                panel: Self.panel, statusItem: statusItem, screens: screens, menuBarHeight: 24
            ) == nil)
    }
}
