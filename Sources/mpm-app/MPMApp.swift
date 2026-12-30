import AppKit
import MPMKit
import OSLog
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
    /// Whether the menu bar shows the states that need attention in color.
    static let menuBarColor = "menuBarColor"
    /// The build of the last update of the app that a notification announced:
    /// each build gets one notification.
    static let notifiedUpdateBuild = "notifiedUpdateBuild"
    /// Whether a notification announces an update of the app that the panel
    /// offers.
    static let notifyAppUpdate = "notifyAppUpdate"
    /// Whether a notification reports a check that fails.
    static let notifyFailedCheck = "notifyFailedCheck"
    /// Whether a notification reports an upgrade that ends in the panel.
    static let notifyFinishedUpgrade = "notifyFinishedUpgrade"
    /// Whether a notification reports the packages that a check finds newly
    /// outdated.
    static let notifyNewOutdated = "notifyNewOutdated"
    /// The update that the panel offers, in the form of
    /// `PendingUpdate.dictionary`.
    static let pendingUpdate = "pendingUpdate"
    /// The interval between two automatic checks, in hours: see
    /// `RefreshInterval`.
    static let refreshIntervalHours = "refreshIntervalHours"
    /// Whether the touch area of each small control shows over the control:
    /// see `TouchTarget`. No setting turns it on: the renderer of `tools/`
    /// does, for the touchscreen pictures of the docs.
    ///
    /// Once set, it also decides the height of the rows of the panel, in place
    /// of the way the panel opened: see `PanelInput.rowHeight`. The desktop
    /// capture of `tools/` turns it off for a picture of the panel of a click,
    /// since it opens the panel with an accessibility press.
    static let showsTouchTargets = "showsTouchTargets"
    static let tableRendering = "tableRendering"
    /// An `UpgradeIndicator` raw value.
    static let upgradeIndicator = "upgradeIndicator"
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
            SettingsRoot()
                .environment(store)
                .environment(updater)
        }
        // Without a default size, the window opens at a size of SwiftUI's own,
        // not at the ideal size of the view. It resizes down to the minimum
        // size of the view, once `SettingsWindow` makes it resizable.
        .defaultSize(SettingsView.idealSize)
        .windowResizability(.contentMinSize)
        .commands {
            AboutCommand()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Accessory even when launched bare via `swift run` (no Info.plist).
        NSApp.setActivationPolicy(.accessory)
        applyLaunchAtLoginDefault()
        PanelInput.shared.watchClicks()
    }

    /// Registers the app as a login item at its first launch from an
    /// Applications folder: see `LaunchAtLoginDefault`.
    private func applyLaunchAtLoginDefault() {
        let defaults = UserDefaults.standard
        guard
            LaunchAtLoginDefault.shouldApply(
                applied: defaults.bool(forKey: PrefKey.launchAtLoginDefaulted),
                bundlePath: Bundle.main.bundlePath,
                home: NSHomeDirectory()
            )
        else {
            return
        }
        let service = SMAppService.mainApp
        // A login item that the user already turned on, or that waits for
        // their approval in System Settings, stays as it is. On macOS 27.3, an
        // app never registered reads `.notFound`, not `.notRegistered`.
        if service.status != .enabled, service.status != .requiresApproval {
            do {
                try service.register()
            } catch {
                Self.log.error("Cannot turn on Launch at login: \(error.localizedDescription, privacy: .public)")
            }
        }
        // The default counts as applied once the service took it: a failed
        // registration tries again at the next launch.
        let status = service.status
        Self.log.info("Launch at login status after the default: \(status.rawValue, privacy: .public)")
        if status == .enabled || status == .requiresApproval {
            defaults.set(true, forKey: PrefKey.launchAtLoginDefaulted)
        }
    }

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "mpm-app", category: "launch-at-login")

    /// The category of the log of the panel openings: see `PanelInput`.
    private static let panelLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "mpm-app", category: "panel")

    /// Records each activation of mpm, between the panel openings.
    func applicationDidBecomeActive(_ notification: Notification) {
        Self.panelLog.notice("mpm became active, event \(String(describing: NSApp.currentEvent), privacy: .public)")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}
