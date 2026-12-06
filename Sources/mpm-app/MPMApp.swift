import AppKit
import MPMKit
import SwiftUI

/// UserDefaults keys shared between views and the store.
enum PrefKey {
    static let groupByManager = "groupByManager"
    static let refreshIntervalHours = "refreshIntervalHours"
    static let selectedManagers = "selectedManagers"
    static let tableRendering = "tableRendering"
}

@main
enum Main {
    @MainActor
    static func main() {
        if CommandLine.arguments.contains("--status") {
            StatusCommand.run()
        } else {
            MPMApp.main()
        }
    }
}

struct MPMApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = AppStore()

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environment(store)
        } label: {
            MenuBarLabel(
                snapshot: store.snapshot,
                isRefreshing: store.isRefreshing,
                hasError: store.lastRefreshError != nil || (store.snapshot?.totalErrors ?? 0) > 0
            )
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(store)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory even when launched bare via `swift run` (no Info.plist).
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
