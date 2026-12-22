import AppKit
import MPMKit
import ServiceManagement
import SwiftUI

/// UserDefaults keys shared between views and the store.
enum PrefKey {
    /// A `CooldownPolicy` raw value.
    static let cooldownPolicy = "cooldownPolicy"
    /// Comma-separated ids of the manager sections unfolded in grouped mode.
    static let expandedManagers = "expandedManagers"
    static let groupByManager = "groupByManager"
    /// Whether a launch applied the default of *Launch at login*: see
    /// `LaunchAtLoginDefault`.
    static let launchAtLoginDefaulted = "launchAtLoginDefaulted"
    /// Comma-separated ids of the managers whose switch differs from the
    /// default policy.
    static let managerExceptions = "managerExceptions"
    /// A `ManagerPolicy` raw value.
    static let managerPolicy = "managerPolicy"
    static let refreshIntervalHours = "refreshIntervalHours"
    static let tableRendering = "tableRendering"
    /// Whether an upgrade runs in Terminal by default, rather than in the panel.
    static let upgradeInTerminal = "upgradeInTerminal"
}

/// What mpm does with a manager that the exceptions do not list, a manager
/// it finds later included.
enum ManagerPolicy: String {
    /// Check every manager, except those turned off.
    case acceptAll
    /// Check no manager, except those turned on.
    case blockAll
}

extension CooldownPolicy {
    /// Upgrades the managers that cannot enforce the cooldown, where mpm's own
    /// default skips them with a warning.
    static let appDefault = CooldownPolicy.bestEffort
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
    @State private var store: AppStore
    @State private var updater: AppUpdater

    init() {
        // The updater waits for the upgrades of the store before a relaunch.
        let store = AppStore()
        self.store = store
        updater = AppUpdater(store: store)
    }

    var body: some Scene {
        MenuBarExtra {
            PanelView()
                .environment(store)
                .environment(updater)
        } label: {
            MenuBarLabel(
                snapshot: store.snapshot,
                isRefreshing: store.isRefreshing,
                isUpgrading: store.isUpgradingAnything,
                hasError: store.lastRefreshError != nil || (store.snapshot?.totalErrors ?? 0) > 0
            )
        }
        // The `.menu` style takes plain menu items only: it has no room for the
        // console of an upgrade, the accordions of the manager sections, or the
        // spinner of a running row.
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(store)
                .environment(updater)
        }
        // Without a default size, the window opens at a size of SwiftUI's own,
        // not at the ideal size of the view. It resizes down to the minimum
        // size of the view, once `SettingsWindow` makes it resizable.
        .defaultSize(SettingsView.idealSize)
        .windowResizability(.contentMinSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory even when launched bare via `swift run` (no Info.plist).
        NSApp.setActivationPolicy(.accessory)
        applyLaunchAtLoginDefault()
    }

    /// Registers the app as a login item at its first launch from an
    /// Applications folder: see `LaunchAtLoginDefault`.
    private func applyLaunchAtLoginDefault() {
        let defaults = UserDefaults.standard
        guard LaunchAtLoginDefault.shouldApply(
            applied: defaults.bool(forKey: PrefKey.launchAtLoginDefaulted),
            bundlePath: Bundle.main.bundlePath,
            home: NSHomeDirectory()
        ) else {
            return
        }
        // A login item that the user already turned on, or that waits for
        // their approval in System Settings, stays as it is.
        if SMAppService.mainApp.status == .notRegistered {
            try? SMAppService.mainApp.register()
        }
        defaults.set(true, forKey: PrefKey.launchAtLoginDefaulted)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
