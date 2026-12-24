import AppKit
import MPMKit
import SwiftUI

/// What the menu bar shows while an upgrade runs.
enum UpgradeIndicator: String, CaseIterable {
    /// A spinner like the one of the panel, which turns until the upgrade
    /// ends.
    case spinner
    /// A still hourglass.
    case hourglass

    static let appDefault = UpgradeIndicator.spinner
}

/// The menubar item: a package box with the outdated count, mirroring the
/// plugin's `🎁↑N` / `📦✓` / `⚠️` states with SF Symbols.
struct MenuBarLabel: View {
    let snapshot: OutdatedSnapshot?
    let isRefreshing: Bool
    /// An upgrade runs, in the panel or in Terminal.
    let isUpgrading: Bool
    let hasError: Bool

    @AppStorage(PrefKey.upgradeIndicator) private var indicator = UpgradeIndicator.appDefault
    @AppStorage(PrefKey.menuBarColor) private var colored = false

    /// The frame of `MenuBarSpinner` that the menu bar shows.
    @State private var frame = 0

    var body: some View {
        HStack(spacing: 2) {
            if spins {
                Image(nsImage: MenuBarSpinner.frames[frame])
            } else if let tinted {
                Image(nsImage: tinted)
            } else {
                Image(systemName: symbolName)
            }
            if let count = badgeCount {
                Text(verbatim: "\(count)")
            }
        }
        .accessibilityLabel(accessibilityText)
        // The label of a `MenuBarExtra` draws a still image, where a
        // `ProgressView` does not turn: the spinner turns by a new frame at
        // each tick.
        .task(id: spins) {
            guard spins else {
                return
            }
            while !Task.isCancelled {
                try? await Task.sleep(for: MenuBarSpinner.tick)
                frame = (frame + 1) % MenuBarSpinner.frames.count
            }
        }
    }

    /// Whether the menu bar shows the spinner rather than a symbol.
    private var spins: Bool {
        isUpgrading && indicator == .spinner
    }

    /// The symbol in color, for a state that needs attention when the
    /// Settings ask for colors: the other states keep the color of the menu
    /// bar.
    private var tinted: NSImage? {
        guard colored, !isUpgrading, !isRefreshing else {
            return nil
        }
        if hasError {
            return MenuBarSymbol.error
        }
        if badgeCount != nil {
            return MenuBarSymbol.outdated
        }
        return nil
    }

    private var badgeCount: Int? {
        guard let snapshot, snapshot.totalOutdated > 0 else {
            return nil
        }
        return snapshot.totalOutdated
    }

    private var symbolName: String {
        // An up arrow marks a click that installs a new version, never a
        // state: see AGENTS.md.
        if isUpgrading {
            return "hourglass"
        }
        if isRefreshing {
            return "shippingbox.circle"
        }
        if hasError {
            return "exclamationmark.triangle"
        }
        if badgeCount != nil {
            return "shippingbox.fill"
        }
        return "shippingbox"
    }

    private var accessibilityText: String {
        if isUpgrading {
            return "mpm, upgrading packages"
        }
        if isRefreshing {
            return "mpm, checking for outdated packages"
        }
        // In the order of `symbolName`. The triangle of an error takes the
        // place of the box, and the count stays beside it.
        if hasError {
            return badgeCount.map { "mpm, a check failed, \($0) outdated packages" } ?? "mpm, a check failed"
        }
        if let count = badgeCount {
            return "mpm, \(count) outdated packages"
        }
        return "mpm, all packages up to date"
    }
}

/// The symbols of the menu bar in color, which the menu bar draws as they are.
///
/// A symbol in the label of a `MenuBarExtra` takes the color of the menu bar,
/// whatever its style: only an image that is no template keeps its colors.
@MainActor
enum MenuBarSymbol {
    /// The triangle of an error, in yellow with a black mark: the white mark
    /// of the multicolor symbol reads at 1.5:1 at best on the yellow. With
    /// *Group packages by manager* on, the panel shows the same triangle in
    /// the header of a manager that failed.
    static let error = symbol(
        "exclamationmark.triangle.fill", NSImage.SymbolConfiguration(paletteColors: [.black, .systemYellow])
    )

    /// The box of outdated packages, in the accent color that marks a new
    /// version of mpm.app in the panel.
    static let outdated = symbol(
        "shippingbox.fill", NSImage.SymbolConfiguration(paletteColors: [.controlAccentColor])
    )

    /// Size of the symbols, the one of the text of the menu bar.
    private static let size = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize, weight: .regular)

    private static func symbol(_ name: String, _ colors: NSImage.SymbolConfiguration) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(size.applying(colors))
        image?.isTemplate = false
        return image
    }
}

/// The frames of the spinner of the menu bar: twelve spokes, the leading one
/// opaque and the others fading behind it, like the spinner of macOS.
///
/// Template images, which the menu bar draws in the color of its text.
@MainActor
enum MenuBarSpinner {
    /// Time from one frame to the next: a turn takes one second.
    static let tick = Duration.milliseconds(83)

    static let frames: [NSImage] = (0..<spokes).map(frame)

    private static let spokes = 12

    /// Side of a frame in points, the size of a symbol of the menu bar.
    private static let side: CGFloat = 16

    private static func frame(_ index: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            let center = NSPoint(x: rect.midX, y: rect.midY)
            for spoke in 0..<spokes {
                // Clockwise from the top.
                let angle = CGFloat.pi / 2 - CGFloat(spoke) * 2 * .pi / CGFloat(spokes)
                let behind = (index - spoke + spokes) % spokes
                let path = NSBezierPath()
                path.move(to: NSPoint(x: center.x + 3.5 * cos(angle), y: center.y + 3.5 * sin(angle)))
                path.line(to: NSPoint(x: center.x + 7 * cos(angle), y: center.y + 7 * sin(angle)))
                path.lineWidth = 1.6
                path.lineCapStyle = .round
                NSColor.black.withAlphaComponent(1 - CGFloat(behind) * 0.07).setStroke()
                path.stroke()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
