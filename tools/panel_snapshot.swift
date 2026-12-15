// Renders the Settings of mpm.app to a PNG file for the documentation, or its
// menu bar panel for a local look at a change of the panel.
//
// tools/panel_screenshots_update.py compiles this file with the sources of the
// app into one module, then runs it once per picture. The real panel cannot be
// opened without Accessibility, because the status item of SwiftUI ignores a
// synthetic click. So this hosts the real PanelView or SettingsView of a real
// AppStore in an offscreen window, against the stand-in `mpm` that
// MPM_APP_BINARY names.
//
// To probe how the real `MenuBarExtraWindow` behaves, like how it resizes, a
// process can open its own panel through private AppKit API: read `_statusItem`
// from the `NSStatusBarButton`, then call `_requestExpandedInterfaceSession` on
// it. Private API, so fit for a throwaway probe only, never for the app.
//
// One picture per process: the window, the store and its refresh are built
// once, and the footer of the panel is re-dated before the draw (see
// FOOTER_AGE).
//
// Arguments: <output PNG> <light|dark> <panel|settings> [-prefKey value ...]

import AppKit
import SwiftUI

/// Seconds the last check is made to look old before the panel is drawn.
///
/// The footer formats that age relatively. `Date.RelativeFormatStyle` rounds to
/// the nearest minute, so 75 seconds reads `1 minute ago` and keeps reading it
/// for any draw that lands under 14 seconds later. At the age a fresh decode
/// carries, the reading flips between `now` and `1 second ago` from run to run.
let FOOTER_AGE: TimeInterval = 75

/// Width of the Settings, in points: the ideal width of `SettingsView`, which
/// its window opens at.
let SETTINGS_WIDTH = SettingsView.idealSize.width

/// A window that draws its controls like the key window.
///
/// This process cannot become active, so its window draws every switch and
/// selected segment in the gray of an inactive window, where the Settings that
/// a user looks at show them in the accent color. AppKit asks the window for
/// `hasKeyAppearance` before it draws a control active. That method is private
/// API: if a later macOS drops it, the pictures go back to the gray look.
final class KeyLookWindow: NSWindow {
    @objc(hasKeyAppearance)
    func drawsLikeKeyWindow() -> Bool {
        true
    }
}

/// Turns the main run loop until `done` holds, for `timeout` seconds at most.
///
/// - Returns: Whether `done` held in time.
@MainActor
func runLoop(for timeout: TimeInterval, until done: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !done() {
        guard Date() < deadline else {
            return false
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
    }
    return true
}

/// Hosts the panel in `window`, at the size the panel asks for.
@MainActor
func hostPanel(store: AppStore, in window: NSWindow) -> NSViewController {
    let root = PanelView()
        .environment(store)
        .background(Color(nsColor: .windowBackgroundColor))
    let controller = NSHostingController(rootView: root)
    let hosting = controller.view
    hosting.appearance = window.appearance
    window.contentView = hosting
    // Let the measures taken during layout feed back into the state.
    for _ in 0..<3 {
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
    let size = hosting.fittingSize
    window.setContentSize(size)
    hosting.frame = NSRect(origin: .zero, size: size)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    return controller
}

/// The first scroll view in `view` and its subviews.
@MainActor
func firstScrollView(in view: NSView) -> NSScrollView? {
    if let scrollView = view as? NSScrollView {
        return scrollView
    }
    for subview in view.subviews {
        if let scrollView = firstScrollView(in: subview) {
            return scrollView
        }
    }
    return nil
}

/// Hosts the Settings in `window`, as tall as their content.
///
/// The window of the app opens shorter than the form and scrolls. The picture
/// holds every row instead, so the window grows to the height of the scroll
/// view that backs the grouped form.
@MainActor
func hostSettings(store: AppStore, in window: NSWindow) -> NSViewController? {
    let updater = AppUpdater(store: store)
    updater.showControlsWithoutSparkle()
    let root = SettingsView()
        .environment(store)
        .environment(updater)
    let controller = NSHostingController(rootView: root)
    let hosting = controller.view
    hosting.appearance = window.appearance
    window.contentView = hosting
    window.setContentSize(NSSize(width: SETTINGS_WIDTH, height: SettingsView.idealSize.height))
    // The view reads the configuration and the managers of mpm as it appears.
    let loaded = runLoop(for: 60) {
        store.mpmConfiguration != nil && !store.managersInventory.isEmpty
    }
    guard loaded else {
        print("the Settings did not load the configuration and the managers of mpm")
        return nil
    }
    // The stand-in sits in the scratch home, whose path changes from run to
    // run: the Settings must write it from `~`. They cannot when the home is
    // spelled through `/private`, which `NSHomeDirectory()` drops.
    let shown = (store.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath }) ?? "none"
    guard shown.hasPrefix("~/") else {
        print("the Settings show the stand-in mpm out of the home folder: \(shown)")
        return nil
    }
    guard let scrollView = firstScrollView(in: hosting), let document = scrollView.documentView else {
        print("no scroll view in the Settings")
        return nil
    }
    var height: CGFloat = 0
    for _ in 0..<5 {
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        let insets = scrollView.contentInsets
        let needed = (document.frame.height + insets.top + insets.bottom).rounded(.up)
        if needed == height {
            break
        }
        height = needed
        window.setContentSize(NSSize(width: SETTINGS_WIDTH, height: height))
        hosting.frame = NSRect(x: 0, y: 0, width: SETTINGS_WIDTH, height: height)
    }
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    // A form that still scrolls would leave rows out of the picture.
    let visible = scrollView.contentView.bounds.height
    guard document.frame.height <= visible + 1 else {
        print("the Settings still scroll: \(Int(document.frame.height)) pt of rows in \(Int(visible)) pt")
        return nil
    }
    return controller
}

/// Draws `view` into a PNG file at 2x, like a Retina screen.
@MainActor
func writePNG(of view: NSView, to output: URL) -> Int32 {
    // A bitmap of twice the pixels for the same size in points, in the color
    // space the view caches with. The bitmap that
    // `bitmapImageRepForCachingDisplay` returns is 1x off screen.
    let size = view.bounds.size
    guard let template = view.bitmapImageRepForCachingDisplay(in: view.bounds),
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(size.width * 2),
            pixelsHigh: Int(size.height * 2),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: template.colorSpaceName,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
    else {
        print("no bitmap for the view")
        return 1
    }
    bitmap.size = size
    view.cacheDisplay(in: view.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        print("no PNG for the view")
        return 1
    }
    do {
        try png.write(to: output)
    } catch {
        print("cannot write \(output.path): \(error)")
        return 1
    }
    print("wrote \(output.path) (\(Int(size.width))x\(Int(size.height)) pt at 2x)")
    return 0
}

@MainActor
func render() -> Int32 {
    let arguments = CommandLine.arguments
    let appearances: [String: NSAppearance.Name] = ["light": .aqua, "dark": .darkAqua]
    guard arguments.count >= 4, let appearanceName = appearances[arguments[2]],
        ["panel", "settings"].contains(arguments[3])
    else {
        print("usage: panel-snapshot <output PNG> <light|dark> <panel|settings> [-prefKey value ...]")
        return 2
    }
    let output = URL(fileURLWithPath: arguments[1])

    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    // This program runs outside a bundle, with the generic icon of macOS: give
    // it the icon of the app, which the Settings show.
    guard let iconPath = ProcessInfo.processInfo.environment["SNAPSHOT_APP_ICON"],
        let icon = NSImage(contentsOfFile: iconPath)
    else {
        print("SNAPSHOT_APP_ICON names no icon of the app to read")
        return 2
    }
    app.applicationIconImage = icon

    // The store refreshes on its own at start: wait for that refresh to end.
    let store = AppStore()
    _ = runLoop(for: 90) {
        let refreshDone = !store.isRefreshing && (store.snapshot != nil || store.lastRefreshError != nil)
        return refreshDone && store.mpmVersion != nil
    }
    guard let snapshot = store.snapshot else {
        print("no snapshot: \(store.lastRefreshError ?? "the refresh did not end")")
        return 1
    }
    print(
        "snapshot: \(snapshot.totalOutdated) packages, \(snapshot.managers.count) managers, "
            + "\(snapshot.totalErrors) errors"
    )

    let window = KeyLookWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.appearance = NSAppearance(named: appearanceName)
    let controller: NSViewController?
    if arguments[3] == "panel" {
        store.pinSnapshotDate(Date().addingTimeInterval(-FOOTER_AGE))
        controller = hostPanel(store: store, in: window)
    } else {
        controller = hostSettings(store: store, in: window)
    }
    guard let controller else {
        return 1
    }
    return writePNG(of: controller.view, to: output)
}

exit(MainActor.assumeIsolated { render() })
