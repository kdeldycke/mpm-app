// Renders the Settings of mpm.app to a PNG file for the documentation, or its
// menu bar panel: with the update row of the app, or during and after the
// upgrade of a package, for the tutorial.
//
// tools/panel_screenshots_update.py compiles this file with the sources of the
// app into one module, then runs it once per picture. The real panel cannot be
// opened without Accessibility, because the status item of SwiftUI ignores a
// synthetic click. So this hosts the real PanelView or SettingsView of a real
// AppStore in an offscreen window, against the stand-in `mpm` that
// MPM_APP_BINARY names.
//
// An upgrade runs for real: the store calls the stand-in, which answers with a
// recorded report. The stand-in waits for the file that FAKE_MPM_GATE names
// before it answers, so the picture of a running upgrade is drawn while the
// stand-in waits, and the gate opens after the draw.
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
// Arguments: <output PNG> <light|dark> <view> [-prefKey value ...], where the
// view is one of VIEWS.

import AppKit
import SwiftUI

/// The views that a picture can draw: the panel in four states, then each pane
/// of the Settings.
let VIEWS = ["panel", "panel-update", "panel-upgrade-running", "panel-upgrade-done"]
    + SettingsPane.allCases.map { "settings-\($0.rawValue)" }

/// The update that the update row of the panel offers, and the version of the
/// app it replaces.
///
/// Fixed versions, so that the picture changes with the row and not with each
/// release of the app.
let OFFERED_UPDATE = PendingUpdate(version: "1.0.0", build: "1")
let INSTALLED_VERSION = "0.9.2"

/// The manager and the package that the pictures of an upgrade upgrade: the
/// outdated fixture lists the package, and the recorded report of the stand-in
/// `mpm` names it.
let UPGRADED_MANAGER = "npm"
let UPGRADED_PACKAGE = "typescript"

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

/// Hosts the panel in `window`, at the size the panel asks for. The panel shows
/// the update row of `updater`, when it has one.
@MainActor
func hostPanel(store: AppStore, updater: AppUpdater?, in window: NSWindow) -> NSViewController {
    let root = PanelView()
        .environment(store)
        .environment(updater)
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

/// The scroll view of the form of a pane: the widest one, as the list of the
/// sidebar has its own.
@MainActor
func formScrollView(in view: NSView) -> NSScrollView? {
    var found: [NSScrollView] = []
    func collect(_ view: NSView) {
        if let scrollView = view as? NSScrollView {
            found.append(scrollView)
        }
        view.subviews.forEach(collect)
    }
    collect(view)
    return found.max { $0.frame.width < $1.frame.width }
}

/// Hosts the Settings on `pane` in `window`, as tall as the form of the pane.
///
/// The window of the app opens shorter than the form and scrolls. The picture
/// holds every row instead, so the window grows to the height of the scroll
/// view that backs the grouped form.
@MainActor
func hostSettings(store: AppStore, pane: SettingsPane, in window: NSWindow) -> NSViewController? {
    let updater = AppUpdater(store: store)
    updater.showControlsWithoutSparkle()
    let root = SettingsView(pane: pane)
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
    guard let scrollView = formScrollView(in: hosting), let document = scrollView.documentView else {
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

/// Upgrades UPGRADED_PACKAGE from the panel, then waits until the upgrade runs,
/// or until it ended and the check that follows it ended too.
///
/// - Parameters:
///   - gate: The file that lets the stand-in `mpm` answer.
///   - finished: Whether to wait for the end of the upgrade. The gate opens
///     first then, so the stand-in answers at once.
@MainActor
func upgrade(store: AppStore, gate: String, finished: Bool) -> Bool {
    guard let manager = store.snapshot?.managers.first(where: { $0.id == UPGRADED_MANAGER }),
        let package = manager.packages.first(where: { $0.id == UPGRADED_PACKAGE })
    else {
        print("the snapshot lists no \(UPGRADED_PACKAGE) of \(UPGRADED_MANAGER)")
        return false
    }
    if finished {
        FileManager.default.createFile(atPath: gate, contents: nil)
    }
    store.upgradePackage(package, manager: manager)
    guard finished else {
        return runLoop(for: 30) { store.activeJob?.isRunning == true }
    }
    // The check after the upgrade ends with a snapshot that lists the package
    // no more.
    return runLoop(for: 90) {
        let listed = store.snapshot?.managers.contains { $0.packages.contains { $0.id == UPGRADED_PACKAGE } }
        return store.activeJob?.isRunning == false && !store.isRefreshing && listed == false
    }
}

@MainActor
func render() -> Int32 {
    let arguments = CommandLine.arguments
    let appearances: [String: NSAppearance.Name] = ["light": .aqua, "dark": .darkAqua]
    guard arguments.count >= 4, let appearanceName = appearances[arguments[2]],
        VIEWS.contains(arguments[3])
    else {
        print("usage: panel-snapshot <output PNG> <light|dark> <\(VIEWS.joined(separator: "|"))> [-prefKey value ...]")
        return 2
    }
    let view = arguments[3]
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
    if view.hasPrefix("settings-") {
        guard let pane = SettingsPane(rawValue: String(view.dropFirst("settings-".count))),
            let controller = hostSettings(store: store, pane: pane, in: window)
        else {
            return 1
        }
        return writePNG(of: controller.view, to: output)
    }

    var updater: AppUpdater?
    if view == "panel-update" {
        updater = AppUpdater(store: store)
        updater?.showPendingUpdateWithoutSparkle(OFFERED_UPDATE, installedVersion: INSTALLED_VERSION)
    }
    let gate = ProcessInfo.processInfo.environment["FAKE_MPM_GATE"] ?? ""
    if view.hasPrefix("panel-upgrade-") {
        guard !gate.isEmpty else {
            print("FAKE_MPM_GATE names no gate file for the stand-in mpm")
            return 2
        }
        guard upgrade(store: store, gate: gate, finished: view == "panel-upgrade-done") else {
            print("the upgrade did not reach the stage of \(view)")
            return 1
        }
    }
    store.pinSnapshotDate(Date().addingTimeInterval(-FOOTER_AGE))
    let controller = hostPanel(store: store, updater: updater, in: window)
    let status = writePNG(of: controller.view, to: output)
    // Lets a stand-in that still waits answer and exit.
    if !gate.isEmpty {
        FileManager.default.createFile(atPath: gate, contents: nil)
    }
    return status
}

exit(MainActor.assumeIsolated { render() })
