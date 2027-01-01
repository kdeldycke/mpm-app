// Renders the Settings of mpm.app to a PNG file for the documentation, or its
// menu bar panel in one of the states of `views`. Or posts one of its
// notifications, for a photograph.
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
// open, after a check that lists the packages. With FAKE_MPM_CHECK_WAITS, the
// stand-in waits before it lists the packages too, for the picture of the first
// check.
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
// A view of a notification draws nothing. The process brings the app to an
// event, like the end of a check, whose notification goes through the notifier
// of the app. Notification Center then draws it, in the appearance of the
// system, and keeps it on screen once the process ended. The output file gets
// its title and its body, as JSON. macOS takes a notification only from an app
// bundle: tools/notification_screenshots_update.py puts this program in one, and
// photographs the notification.
//
// Arguments: <output file> <light|dark> <view> [-prefKey value ...], where the
// view is one of views.

import AppKit
import SwiftUI
import UserNotifications

/// The start of the name of a view that draws a pane of the Settings: the raw
/// value of the pane follows it.
let settingsViewPrefix = "settings-"

/// The view that draws the *Managers* pane while mpm still lists the managers.
let loadingView = settingsViewPrefix + SettingsPane.managers.rawValue + "-loading"

/// The view that draws the *Managers* pane once mpm failed to list the managers.
let errorView = settingsViewPrefix + SettingsPane.managers.rawValue + "-error"

/// The view that draws the panel during the first check, before any list.
let firstCheckView = "panel-first-check"

/// The view that draws the panel during a search for `searchedText`.
let searchView = "panel-search"

/// The text of that search: the name of a package, and a word in the name of the
/// manager of other packages.
let searchedText = "node"

/// The view that draws the panel after a check that failed.
let failedCheckView = "panel-check-failed"

/// The view that draws the panel after an upgrade that opened no terminal.
let failedTerminalView = "panel-terminal-failed"

/// The start of the name of a view that draws an upgrade.
let upgradeViewPrefix = "panel-upgrade-"

/// How far an upgrade goes before its picture. The view of a stage takes its name
/// after `upgradeViewPrefix`, and each other view of an upgrade draws one that
/// ended.
enum UpgradeStage: String {
    /// mpm runs.
    case running
    /// A click on the spinner stopped the console, and mpm runs on.
    case stopped
    /// mpm ended.
    case ended
}

/// The event that a view of a notification brings the app to. The view takes the
/// name of the event, after `viewPrefix`.
enum NotifiedEvent: String, CaseIterable {
    /// A check ended, after the one of the launch.
    case check
    /// An upgrade ended in the panel.
    case upgrade
    /// The panel offers an update of the app.
    case update

    static let viewPrefix = "notification-"

    var view: String {
        Self.viewPrefix + rawValue
    }
}

/// The views that a picture can draw: the panel in each of its states, then each
/// pane of the Settings, and the first one as it loads and after an error. Last,
/// the notifications, by their event.
///
/// The user defaults alone tell `panel-ungrouped` from `panel`, and the answer of
/// the stand-in `mpm` alone tells `panel-up-to-date` from it.
let views =
    [
        "panel", "panel-ungrouped", firstCheckView, "panel-up-to-date", searchView, "panel-update", failedCheckView,
        failedTerminalView,
    ]
    + ["running", "stopped", "done", "failed", "outcomes", "unchanged"].map { upgradeViewPrefix + $0 }
    + SettingsPane.allCases.map { settingsViewPrefix + $0.rawValue }
    + [loadingView, errorView]
    + NotifiedEvent.allCases.map(\.view)

/// The update that the update row of the panel offers, and the version of the
/// app it replaces.
///
/// Fixed versions, so that the picture changes with the row and not with each
/// release of the app.
let offeredUpdate = PendingUpdate(version: "1.0.0", build: "1")
let installedVersion = "0.9.2"

/// What an upgrade upgrades: a package after its manager, like `npm/typescript`, all
/// the packages of a manager, like `npm`, or `everything`.
let upgradedTarget = ProcessInfo.processInfo.environment["SNAPSHOT_UPGRADES"] ?? ""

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
/// the update row of `updater`, when it has one, and what `search` finds.
@MainActor
func hostPanel(
    store: AppStore, updater: AppUpdater?, search: String?, in window: NSWindow
) -> NSViewController? {
    let root = PanelView()
        .environment(store)
        .environment(updater)
        .background(Color(nsColor: .windowBackgroundColor))
    let controller = NSHostingController(rootView: root)
    let hosting = controller.view
    hosting.appearance = window.appearance
    window.contentView = hosting
    // Let the measures taken during layout feed back into the state.
    func settle() {
        for _ in 0..<3 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        }
    }
    settle()
    if let search {
        guard let field: NSSearchField = descendants(of: hosting).first, field.isEnabled else {
            print("no search field to type in")
            return nil
        }
        // What a key press does: the field changes its text, then sends its action.
        field.stringValue = search
        field.sendAction(field.action, to: field.target)
        settle()
    }
    let size = hosting.fittingSize
    window.setContentSize(size)
    hosting.frame = NSRect(origin: .zero, size: size)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.5))
    return controller
}

/// The views under `view` of the type that the caller asks for, at any depth.
@MainActor
func descendants<Kind: NSView>(of view: NSView) -> [Kind] {
    view.subviews.flatMap { subview in
        [subview as? Kind].compactMap { $0 } + descendants(of: subview)
    }
}

/// The scroll views of the Settings, narrowest first: the list of the sidebar,
/// then the form of the pane.
@MainActor
func scrollViews(in view: NSView) -> [NSScrollView] {
    let found: [NSScrollView] = descendants(of: view)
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
    let left = max(0, Int(frame.minX * scale))
    let right = min(bitmap.pixelsWide, Int(frame.maxX * scale))
    let top = max(0, Int((size.height - frame.maxY) * scale))
    let bottom = min(bitmap.pixelsHigh, Int((size.height - frame.minY) * scale))
    let first = bitmap.bitmapFormat.contains(.alphaFirst) ? 1 : 0
    let threshold = saturation * ((1 << bitmap.bitsPerSample) - 1) / 255
    var pixel = [Int](repeating: 0, count: max(4, bitmap.samplesPerPixel))
    var saturated = 0
    for y in top..<bottom {
        for x in left..<right {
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

/// Finds the package of `upgradedTarget` and its manager in the list of the panel.
@MainActor
func packageToUpgrade(in store: AppStore) -> (package: OutdatedPackage, manager: ManagerOutdated)? {
    for manager in store.snapshot?.managers ?? [] {
        if let package = manager.packages.first(where: { "\(manager.id)/\($0.id)" == upgradedTarget }) {
            return (package, manager)
        }
    }
    print("the snapshot lists no package \(upgradedTarget)")
    return nil
}

/// Starts the upgrade of `upgradedTarget` from the panel, then waits until it reaches
/// `stage`. A stop or an end starts a check, whose end it waits for too.
///
/// - Parameter gate: The file that lets the stand-in `mpm` answer. It opens first for
///   an upgrade that ends, so the stand-in answers at once.
@MainActor
func upgrade(store: AppStore, gate: String, until stage: UpgradeStage) -> Bool {
    let checked = store.snapshot?.generatedAt
    if stage == .ended {
        openGate(gate)
    }
    if upgradedTarget == "everything" {
        store.upgradeEverything()
    } else if let manager = store.snapshot?.managers.first(where: { $0.id == upgradedTarget }) {
        store.upgradeAll(manager: manager)
    } else {
        guard let (package, manager) = packageToUpgrade(in: store) else {
            return false
        }
        store.upgradePackage(package, manager: manager)
    }
    if stage != .ended {
        guard runLoop(for: 30, until: { store.isJobRunning }) else {
            return false
        }
    }
    if stage == .running {
        return true
    }
    if stage == .stopped {
        store.cancelActiveJob()
    }
    // The check after the upgrade ends with a new snapshot.
    return runLoop(for: 90) {
        store.activeJob?.isRunning == false && !store.isRefreshing && store.snapshot?.generatedAt != checked
    }
}

/// The value that an asynchronous call gives to the main run loop.
@MainActor
final class Answer<Value> {
    var value: Value?
}

/// Turns the main run loop until `call` answers, for `timeout` seconds at most.
///
/// - Returns: The answer, or `nil` when none came in time.
@MainActor
func answer<Value>(within timeout: TimeInterval, _ call: @escaping @MainActor () async -> Value) -> Value? {
    let answer = Answer<Value>()
    Task {
        answer.value = await call()
    }
    _ = runLoop(for: timeout) { answer.value != nil }
    return answer.value
}

/// Asks macOS for the right to post notifications, which opens a prompt unless a
/// managed preference grants it, then removes the notifications of an earlier run.
///
/// - Returns: Whether macOS granted the right.
@MainActor
func authorizeNotifications() async -> Bool {
    let center = UNUserNotificationCenter.current()
    guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
        return false
    }
    center.removeAllDeliveredNotifications()
    while await !center.deliveredNotifications().isEmpty {
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
    return true
}

/// Waits for a notification in Notification Center.
@MainActor
func deliveredText() async -> NotificationText {
    while true {
        let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
        if let content = delivered.first?.request.content {
            return NotificationText(title: content.title, body: content.body)
        }
        try? await Task.sleep(nanoseconds: 100_000_000)
    }
}

/// Brings the app to `event`, waits for its notification, then writes the title and
/// the body of the notification to `output`.
@MainActor
func notify(_ event: NotifiedEvent, store: AppStore, gate: String, to output: URL) -> Int32 {
    switch event {
    case .check:
        openGate(gate)
        Task { await store.refresh() }
    case .upgrade:
        guard upgrade(store: store, gate: gate, until: .ended) else {
            print("the upgrade did not end")
            return 1
        }
    case .update:
        store.notifier.post(.appUpdate, NotificationText.appUpdate(version: offeredUpdate.version))
    }
    guard let text = answer(within: 30, deliveredText) else {
        print("Notification Center got no notification")
        return 1
    }
    do {
        try JSONEncoder().encode(["title": text.title, "body": text.body]).write(to: output)
    } catch {
        print("cannot write \(output.path): \(error)")
        return 1
    }
    print("posted \(text.title) | \(text.body)")
    return 0
}

@MainActor
func render() -> Int32 {
    let arguments = CommandLine.arguments
    let appearances: [String: NSAppearance.Name] = ["light": .aqua, "dark": .darkAqua]
    guard arguments.count >= 4, let appearanceName = appearances[arguments[2]],
        views.contains(arguments[3])
    else {
        print("usage: panel-snapshot <output file> <light|dark> <\(views.joined(separator: "|"))> [-prefKey value ...]")
        return 2
    }
    let view = arguments[3]
    let output = URL(fileURLWithPath: arguments[1])
    let onScreen = photographOnScreen && view.hasPrefix(settingsViewPrefix)
    let event = NotifiedEvent.allCases.first { $0.view == view }

    let app = NSApplication.shared
    // An app that may not show windows cannot put the Settings on screen. The app
    // that posts its notifications is an accessory too.
    let isAccessory = onScreen || event != nil
    app.setActivationPolicy(isAccessory ? .accessory : .prohibited)
    if isAccessory {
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

    // `UNUserNotificationCenter` stops a process that runs outside an app bundle. The
    // first check can post a notification, so the right to post comes before it.
    if event != nil {
        guard Notifier().isAvailable, answer(within: 20, authorizeNotifications) == true else {
            print("macOS takes no notification from \(Bundle.main.bundlePath)")
            return 1
        }
    }

    // The store refreshes on its own at start: wait for that refresh to end, or
    // to run for the picture of the first check.
    let store = AppStore()
    _ = runLoop(for: 90) {
        let refreshDone = !store.isRefreshing && (store.snapshot != nil || store.lastRefreshError != nil)
        return (view == firstCheckView ? store.isRefreshing : refreshDone) && store.mpmVersion != nil
    }
    if let snapshot = store.snapshot {
        print(
            "snapshot: \(snapshot.totalOutdated) packages, \(snapshot.managers.count) managers, "
                + "\(snapshot.totalErrors) errors"
        )
    } else if view != firstCheckView {
        print("no snapshot: \(store.lastRefreshError?.transcript ?? "the refresh did not end")")
        // A check that fails has its notification.
        guard event != nil else {
            return 1
        }
    }
    if let event {
        return notify(event, store: store, gate: gate, to: output)
    }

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
        let stage = UpgradeStage(rawValue: String(view.dropFirst(upgradeViewPrefix.count))) ?? .ended
        guard upgrade(store: store, gate: gate, until: stage) else {
            print("the upgrade did not reach the stage of \(view)")
            return 1
        }
    }
    store.pinSnapshotDate(Date().addingTimeInterval(-footerAge))
    let search = view == searchView ? searchedText : nil
    guard let controller = hostPanel(store: store, updater: updater, search: search, in: window) else {
        return 1
    }
    guard view != firstCheckView || (store.isRefreshing && store.snapshot == nil) else {
        print("the stand-in mpm answered before the picture")
        return 1
    }
    return writePNG(of: controller.view, to: output)
}

exit(MainActor.assumeIsolated { render() })
