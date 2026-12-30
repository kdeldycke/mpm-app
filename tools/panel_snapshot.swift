// Renders the Settings of mpm.app to a PNG file for the documentation, or its
// menu bar panel: with the update row of the app, after a failed check, after an
// upgrade that opened no terminal, or during and after an upgrade in the panel,
// for the tutorial.
//
// tools/panel_screenshots_update.py compiles this file with the sources of the
// app into one module, then runs it once per picture. The real panel cannot be
// opened without Accessibility, because the status item of SwiftUI ignores a
// synthetic click. So this hosts the real PanelView or SettingsView of a real
// AppStore in an offscreen window, against the stand-in `mpm` that
// MPM_APP_BINARY names.
//
// An upgrade runs for real: the store calls the stand-in, which answers with the
// report of the picture. The stand-in waits for the file that FAKE_MPM_GATE
// names before it answers to an upgrade or lists the managers, so the picture
// of a running upgrade and the one of a list that loads are drawn while the
// stand-in waits. The gate opens after the draw, or before the call for the
// other pictures. The check of the picture of a failed one runs with the gate
// open, after a check that lists the packages.
//
// To probe how the real `MenuBarExtraWindow` behaves, like how it resizes, a
// process can open its own panel through private AppKit API: read `_statusItem`
// from the `NSStatusBarButton`, then call `_requestExpandedInterfaceSession` on
// it. Private API, so fit for a throwaway probe only, never for the app.
//
// One picture per process: the window, the store and its refresh are built
// once, and the footer of the panel is re-dated before the draw (see
// footerAge).
//
// Off screen, AppKit draws no glass: on macOS 26 the sidebar of the Settings
// comes out as a blank pane, without its rows. With SNAPSHOT_ON_SCREEN set to
// 1, the Settings window goes on screen instead, and `screencapture` takes it
// as the window server composites it (see `photograph`). That takes the Screen
// Recording grant, which a hosted runner holds: a terminal of a Mac would open
// a privacy prompt instead.
//
// Arguments: <output PNG> <light|dark> <view> [-prefKey value ...], where the
// view is one of views.

import AppKit
import SwiftUI

/// The start of the name of a view that draws a pane of the Settings: the raw
/// value of the pane follows it.
let settingsViewPrefix = "settings-"

/// The view that draws the *Managers* pane while mpm still lists the managers.
let loadingView = settingsViewPrefix + SettingsPane.managers.rawValue + "-loading"

/// The view that draws the *Managers* pane once mpm failed to list the managers.
let errorView = settingsViewPrefix + SettingsPane.managers.rawValue + "-error"

/// The view that draws the panel after a check that failed.
let failedCheckView = "panel-check-failed"

/// The view that draws the panel after an upgrade that opened no terminal.
let failedTerminalView = "panel-terminal-failed"

/// The start of the name of a view that draws an upgrade.
let upgradeViewPrefix = "panel-upgrade-"

/// The views that a picture can draw: the panel in eight states, then each pane
/// of the Settings, and the first one as it loads and after an error.
let views =
    ["panel", "panel-update", failedCheckView, failedTerminalView]
    + ["running", "done", "outcomes", "unchanged"].map { upgradeViewPrefix + $0 }
    + SettingsPane.allCases.map { settingsViewPrefix + $0.rawValue }
    + [loadingView, errorView]

/// The update that the update row of the panel offers, and the version of the
/// app it replaces.
///
/// Fixed versions, so that the picture changes with the row and not with each
/// release of the app.
let offeredUpdate = PendingUpdate(version: "1.0.0", build: "1")
let installedVersion = "0.9.2"

/// The manager and the package that the pictures of an upgrade upgrade: the
/// outdated fixture lists the package, and the recorded report of the stand-in
/// `mpm` names it. The picture of the outcomes upgrades everything instead.
let upgradedManager = "npm"
let upgradedPackage = "typescript"

/// Seconds the last check is made to look old before the panel is drawn.
///
/// The footer formats that age relatively. `Date.RelativeFormatStyle` rounds to
/// the nearest minute, so 75 seconds reads `1 minute ago` and keeps reading it
/// for any draw that lands under 14 seconds later. At the age a fresh decode
/// carries, the reading flips between `now` and `1 second ago` from run to run.
let footerAge: TimeInterval = 75

/// Width of the Settings, in points: the ideal width of `SettingsView`, which
/// its window opens at.
let settingsWidth = SettingsView.idealSize.width

/// Whether to photograph the Settings on screen: see the top of this file.
let photographOnScreen = ProcessInfo.processInfo.environment["SNAPSHOT_ON_SCREEN"] == "1"

/// Smallest number of saturated pixels in the sidebar of a photograph whose
/// rows were drawn.
///
/// In the photographs of a macOS 26 runner, the indigo and the blue tiles give
/// about 1200 such pixels each, and the selected row about 12000 more, in the
/// accent color. A sidebar drawn without its rows is gray glass, with none.
let sidebarSaturatedPixels = 1000

/// Gap between the brightest and the darkest channel of a saturated pixel,
/// out of 255. The brown tile is under it, the gray one far under it.
let saturation = 80

/// A window that draws like the key window of a Retina screen.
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

    /// A borderless window never becomes key, and a window on screen that is
    /// not key draws its selected sidebar row in gray.
    override var canBecomeKey: Bool {
        true
    }

    /// Off screen, a window can have a scale of 1. SwiftUI then rounds each
    /// position to a whole point, and the picture shows icons half a point off
    /// the middle of their column.
    override var backingScaleFactor: CGFloat {
        2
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

/// The scroll views of the Settings, narrowest first: the list of the sidebar,
/// then the form of the pane.
@MainActor
func scrollViews(in view: NSView) -> [NSScrollView] {
    var found: [NSScrollView] = []
    func collect(_ view: NSView) {
        if let scrollView = view as? NSScrollView {
            found.append(scrollView)
        }
        view.subviews.forEach(collect)
    }
    collect(view)
    return found.sorted { $0.frame.width < $1.frame.width }
}

/// The scroll view of the form of a pane: the widest one.
@MainActor
func formScrollView(in view: NSView) -> NSScrollView? {
    scrollViews(in: view).last
}

/// Whether the managers of `store` are in the state that `view` draws: listed,
/// still loading, or replaced by the error of mpm.
@MainActor
func managersReady(for view: String, in store: AppStore) -> Bool {
    switch view {
    case errorView:
        return store.managersInventoryError != nil
    case loadingView:
        return store.managersInventory.isEmpty && store.managersInventoryError == nil
    default:
        return !store.managersInventory.isEmpty
    }
}

/// Hosts the pane of the Settings that `view` draws in `window`, as tall as the
/// form of the pane.
///
/// The window of the app opens shorter than the form and scrolls. The picture
/// holds every row instead, so the window grows to the height of the scroll
/// view that backs the grouped form.
@MainActor
func hostSettings(store: AppStore, view: String, in window: NSWindow) -> NSViewController? {
    guard let pane = SettingsPane.allCases.first(where: { view.hasPrefix(settingsViewPrefix + $0.rawValue) }) else {
        print("no pane of the Settings for \(view)")
        return nil
    }
    let updater = AppUpdater(store: store)
    updater.showControlsWithoutSparkle()
    let root = SettingsView(pane: pane)
        .environment(store)
        .environment(updater)
    let controller = NSHostingController(rootView: root)
    let hosting = controller.view
    hosting.appearance = window.appearance
    window.contentView = hosting
    window.setContentSize(NSSize(width: settingsWidth, height: SettingsView.idealSize.height))
    // The view reads the configuration and the managers of mpm as it appears.
    let loaded = runLoop(for: 60) {
        store.mpmConfiguration != nil && managersReady(for: view, in: store)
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
        window.setContentSize(NSSize(width: settingsWidth, height: height))
        hosting.frame = NSRect(x: 0, y: 0, width: settingsWidth, height: height)
    }
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    // A form that still scrolls would leave rows out of the picture.
    let visible = scrollView.contentView.bounds.height
    guard document.frame.height <= visible + 1 else {
        print("the Settings still scroll: \(Int(document.frame.height)) pt of rows in \(Int(visible)) pt")
        return nil
    }
    guard managersReady(for: view, in: store) else {
        print("the stand-in mpm answered before the picture")
        return nil
    }
    return controller
}

/// Draws `view` into a PNG file at 2x, like a Retina screen.
@MainActor
func writePNG(of view: NSView, to output: URL) -> Int32 {
    // A bitmap of twice the pixels for the same size in points, in generic RGB
    // on every screen. The bitmap that `bitmapImageRepForCachingDisplay` returns
    // takes the color space of the window.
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

/// Stops each spinner of `view`, which goes back to its first frame: one that
/// turns would give another photograph at each run.
@MainActor
func stopSpinners(in view: NSView) {
    (view as? NSProgressIndicator)?.stopAnimation(nil)
    view.subviews.forEach(stopSpinners)
}

/// Photographs `window` on screen into a PNG file with `screencapture`, then
/// checks that the photograph is at 2x and that its sidebar drew its rows.
///
/// The screen of a runner is 1x: the caller raises a 2x display first.
///
/// - Parameter sidebar: The scroll view of the list of the sidebar, which takes
///   the focus, like after a click on a row: a list without the focus draws its
///   selected row in gray.
@MainActor
func photograph(_ window: NSWindow, sidebar: NSScrollView, to output: URL) -> Int32 {
    guard let screen = NSScreen.screens.first else {
        print("no screen to put the Settings on")
        return 1
    }
    let visible = screen.visibleFrame
    window.setFrameTopLeftPoint(NSPoint(x: visible.minX + 40, y: visible.maxY - 40))
    NSApp.activate()
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
    window.makeFirstResponder(sidebar.documentView)
    // The window server composites the glass of the window over a few frames.
    RunLoop.main.run(until: Date().addingTimeInterval(2))
    if let content = window.contentView {
        stopSpinners(in: content)
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
    }
    let capture = Process()
    capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    // No sound, no shadow, and this window alone.
    capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", output.path]
    do {
        try capture.run()
    } catch {
        print("cannot run screencapture: \(error)")
        return 1
    }
    capture.waitUntilExit()
    guard capture.terminationStatus == 0,
        let bitmap = NSImageRep(contentsOf: output) as? NSBitmapImageRep
    else {
        print("screencapture took no picture of window \(window.windowNumber): exit \(capture.terminationStatus)")
        return 1
    }
    let size = window.frame.size
    let scale = CGFloat(bitmap.pixelsWide) / size.width
    let shown = String(format: "%.2f", scale)
    print("photographed \(output.path) (\(Int(size.width))x\(Int(size.height)) pt at \(shown)x)")
    guard scale.rounded() >= 2 else {
        print("the window came back at \(shown)x, not 2x")
        return 1
    }
    // The sidebar in the pixels of the photograph, whose rows count from the
    // top.
    let frame = sidebar.convert(sidebar.bounds, to: nil)
    let columns = max(0, Int(frame.minX * scale))..<min(bitmap.pixelsWide, Int(frame.maxX * scale))
    let rows =
        max(
            0, Int((size.height - frame.maxY) * scale))..<min(
            bitmap.pixelsHigh, Int((size.height - frame.minY) * scale))
    let first = bitmap.bitmapFormat.contains(.alphaFirst) ? 1 : 0
    let threshold = saturation * ((1 << bitmap.bitsPerSample) - 1) / 255
    var pixel = [Int](repeating: 0, count: max(4, bitmap.samplesPerPixel))
    var saturated = 0
    for y in rows {
        for x in columns {
            bitmap.getPixel(&pixel, atX: x, y: y)
            let color = pixel[first..<first + 3]
            if let brightest = color.max(), let darkest = color.min(), brightest - darkest > threshold {
                saturated += 1
            }
        }
    }
    print("sidebar: \(saturated) saturated pixels")
    guard saturated >= sidebarSaturatedPixels else {
        print("the sidebar drew no rows: \(saturated) saturated pixels, under \(sidebarSaturatedPixels)")
        return 1
    }
    return 0
}

/// Lets the stand-in `mpm` answer to an upgrade, or list the managers.
///
/// `FileManager.createFile` would not do: in a sandbox, it can fail without an
/// error, and the stand-in then waits for a minute.
func openGate(_ path: String) {
    do {
        try Data().write(to: URL(fileURLWithPath: path))
    } catch {
        print("cannot open the gate \(path): \(error)")
    }
}

/// Finds the package that the pictures upgrade, and its manager, in the list of
/// the panel.
@MainActor
func packageToUpgrade(in store: AppStore) -> (package: OutdatedPackage, manager: ManagerOutdated)? {
    guard let manager = store.snapshot?.managers.first(where: { $0.id == upgradedManager }),
        let package = manager.packages.first(where: { $0.id == upgradedPackage })
    else {
        print("the snapshot lists no \(upgradedPackage) of \(upgradedManager)")
        return nil
    }
    return (package, manager)
}

/// Starts an upgrade from the panel, then waits until it runs, or until it
/// ended and the check that follows it ended too.
///
/// - Parameters:
///   - gate: The file that lets the stand-in `mpm` answer.
///   - everything: Whether to upgrade everything, in place of upgradedPackage.
///   - finished: Whether to wait for the end of the upgrade. The gate opens
///     first then, so the stand-in answers at once.
@MainActor
func upgrade(store: AppStore, gate: String, everything: Bool, finished: Bool) -> Bool {
    let checked = store.snapshot?.generatedAt
    if finished {
        openGate(gate)
    }
    if everything {
        store.upgradeEverything()
    } else {
        guard let (package, manager) = packageToUpgrade(in: store) else {
            return false
        }
        store.upgradePackage(package, manager: manager)
    }
    guard finished else {
        return runLoop(for: 30) { store.activeJob?.isRunning == true }
    }
    // The check after the upgrade ends with a new snapshot.
    return runLoop(for: 90) {
        store.activeJob?.isRunning == false && !store.isRefreshing && store.snapshot?.generatedAt != checked
    }
}

@MainActor
func render() -> Int32 {
    let arguments = CommandLine.arguments
    let appearances: [String: NSAppearance.Name] = ["light": .aqua, "dark": .darkAqua]
    guard arguments.count >= 4, let appearanceName = appearances[arguments[2]],
        views.contains(arguments[3])
    else {
        print("usage: panel-snapshot <output PNG> <light|dark> <\(views.joined(separator: "|"))> [-prefKey value ...]")
        return 2
    }
    let view = arguments[3]
    let output = URL(fileURLWithPath: arguments[1])
    let onScreen = photographOnScreen && view.hasPrefix(settingsViewPrefix)

    let app = NSApplication.shared
    // An app that may not show windows cannot put the Settings on screen.
    app.setActivationPolicy(onScreen ? .accessory : .prohibited)
    if onScreen {
        app.finishLaunching()
    }
    // This program runs outside a bundle, with the generic icon of macOS: give
    // it the icon of the app, which the panel and the Settings show.
    guard let iconPath = ProcessInfo.processInfo.environment["SNAPSHOT_APP_ICON"],
        let icon = NSImage(contentsOfFile: iconPath)
    else {
        print("SNAPSHOT_APP_ICON names no icon of the app to read")
        return 2
    }
    app.applicationIconImage = icon
    guard let gate = ProcessInfo.processInfo.environment["FAKE_MPM_GATE"], !gate.isEmpty else {
        print("FAKE_MPM_GATE names no gate file for the stand-in mpm")
        return 2
    }
    // Lets a stand-in that still waits answer and exit.
    defer {
        openGate(gate)
    }

    // The store refreshes on its own at start: wait for that refresh to end.
    let store = AppStore()
    _ = runLoop(for: 90) {
        let refreshDone = !store.isRefreshing && (store.snapshot != nil || store.lastRefreshError != nil)
        return refreshDone && store.mpmVersion != nil
    }
    guard let snapshot = store.snapshot else {
        print("no snapshot: \(store.lastRefreshError?.transcript ?? "the refresh did not end")")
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
    if view.hasPrefix(settingsViewPrefix) {
        if view != loadingView {
            openGate(gate)
        }
        guard let controller = hostSettings(store: store, view: view, in: window) else {
            return 1
        }
        guard onScreen else {
            return writePNG(of: controller.view, to: output)
        }
        let found = scrollViews(in: controller.view)
        guard found.count > 1, let sidebar = found.first else {
            print("no list in the sidebar of the Settings")
            return 1
        }
        return photograph(window, sidebar: sidebar, to: output)
    }

    var updater: AppUpdater?
    if view == "panel-update" {
        updater = AppUpdater(store: store)
        updater?.showPendingUpdateWithoutSparkle(offeredUpdate, installedVersion: installedVersion)
    }
    if view == failedCheckView {
        openGate(gate)
        Task { await store.refresh() }
        guard runLoop(for: 30, until: { store.lastRefreshError != nil }) else {
            print("the check did not fail")
            return 1
        }
    }
    if view == failedTerminalView {
        guard let (package, manager) = packageToUpgrade(in: store) else {
            return 1
        }
        store.openScript = { _ in false }
        store.upgradePackage(package, manager: manager, inTerminal: true)
        guard store.terminalError != nil else {
            print("the upgrade opened a terminal")
            return 1
        }
    }
    if view.hasPrefix(upgradeViewPrefix) {
        let reached = upgrade(
            store: store,
            gate: gate,
            everything: view == upgradeViewPrefix + "outcomes",
            finished: view != upgradeViewPrefix + "running"
        )
        guard reached else {
            print("the upgrade did not reach the stage of \(view)")
            return 1
        }
    }
    store.pinSnapshotDate(Date().addingTimeInterval(-footerAge))
    let controller = hostPanel(store: store, updater: updater, in: window)
    return writePNG(of: controller.view, to: output)
}

exit(MainActor.assumeIsolated { render() })
