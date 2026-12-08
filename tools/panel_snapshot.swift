// Renders the menu bar panel of mpm.app to a PNG file, for the documentation.
//
// tools/panel_screenshots_update.py compiles this file with the sources of the
// app into one module, then runs it once per appearance. The real panel cannot
// be opened without Accessibility, because the status item of SwiftUI ignores a
// synthetic click. So this hosts the real PanelView of a real AppStore in an
// offscreen window, against the stand-in `mpm` that MPM_APP_BINARY names.
//
// To probe how the real `MenuBarExtraWindow` behaves, like how it resizes, a
// process can open its own panel through private AppKit API: read `_statusItem`
// from the `NSStatusBarButton`, then call `_requestExpandedInterfaceSession` on
// it. Private API, so fit for a throwaway probe only, never for the app.
//
// One appearance per process: the window, the store and its refresh are built
// once, and the footer is re-dated before the draw (see FOOTER_AGE).
//
// Arguments: <output PNG> <light|dark> [-prefKey value ...]

import AppKit
import SwiftUI

/// Seconds the last check is made to look old before the panel is drawn.
///
/// The footer formats that age relatively. `Date.RelativeFormatStyle` rounds to
/// the nearest minute, so 75 seconds reads `1 minute ago` and keeps reading it
/// for any draw that lands under 14 seconds later. At the age a fresh decode
/// carries, the reading flips between `now` and `1 second ago` from run to run.
let FOOTER_AGE: TimeInterval = 75

@MainActor
func renderPanel() -> Int32 {
    let arguments = CommandLine.arguments
    let appearances: [String: NSAppearance.Name] = ["light": .aqua, "dark": .darkAqua]
    guard arguments.count >= 3, let appearanceName = appearances[arguments[2]] else {
        print("usage: panel-snapshot <output PNG> <light|dark> [-prefKey value ...]")
        return 2
    }
    let output = URL(fileURLWithPath: arguments[1])

    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    // The store refreshes on its own at start: wait for that refresh to end.
    let store = AppStore()
    let deadline = Date().addingTimeInterval(90)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let refreshDone = !store.isRefreshing && (store.snapshot != nil || store.lastRefreshError != nil)
        if refreshDone, store.mpmVersion != nil {
            break
        }
    }
    guard let snapshot = store.snapshot else {
        print("no snapshot: \(store.lastRefreshError ?? "the refresh did not end")")
        return 1
    }
    print(
        "snapshot: \(snapshot.totalOutdated) packages, \(snapshot.managers.count) managers, "
            + "\(snapshot.totalErrors) errors"
    )
    store.pinSnapshotDate(Date().addingTimeInterval(-FOOTER_AGE))

    let appearance = NSAppearance(named: appearanceName)
    let root = PanelView()
        .environment(store)
        .background(Color(nsColor: .windowBackgroundColor))
    let controller = NSHostingController(rootView: root)
    let hosting = controller.view
    hosting.appearance = appearance
    let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.appearance = appearance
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

    // Render at 2x, like a Retina screen: a bitmap of twice the pixels for the
    // same size in points, in the color space the view caches with. The bitmap
    // that `bitmapImageRepForCachingDisplay` returns is 1x off screen.
    guard let template = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds),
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
        print("no bitmap for the panel")
        return 1
    }
    bitmap.size = size
    hosting.cacheDisplay(in: hosting.bounds, to: bitmap)
    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        print("no PNG for the panel")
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

exit(MainActor.assumeIsolated { renderPanel() })
