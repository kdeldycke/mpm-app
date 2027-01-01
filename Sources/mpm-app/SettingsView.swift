import AppKit
import ColorSync
import MPMKit
import OSLog
import ServiceManagement
import SwiftUI

/// Opens the Settings window in front of the windows of other apps, on the
/// screen the user works on, and lets the user resize it.
///
/// mpm is an accessory app, with no Dock icon: `SettingsLink` opens its window
/// without making the app active, so the window lands behind the app the user
/// was in. The app activates itself first, then lifts the window once SwiftUI
/// has created it.
///
/// While the Settings are open, mpm is a regular app, with a Dock icon and its
/// menus in the menu bar. An accessory app has no menu bar: the menu bar keeps
/// the menus of the last regular app, and a click on it makes that app active.
/// On macOS 27.3, a click on the icon of mpm does the same. That app then
/// brings a window to the front, and the screen moves to the Space of that
/// window. mpm becomes an accessory app again once the Settings are closed
/// and another app is active: an active app that becomes an accessory app
/// makes macOS activate the last regular app, with the same move.
///
/// Over an app in full screen, mpm stays an accessory app: on macOS 27.3, the
/// activation of a regular app whose Settings are open on a desktop Space moves
/// the screen there. The Settings open over the app, with no Dock icon and no
/// menus of mpm, and mpm gives the focus back to the app once they close. mpm
/// becomes active only once the Settings stand on the Space of that app: see
/// `activateOverFullScreen`.
/// Settings that end on a desktop Space, like when that app leaves full screen,
/// make mpm a regular app again: see `becomeRegularOnDesktop`.
///
/// Settings that the user closed open fresh: at their ideal size, in the
/// middle of the screen of the panel, on their first pane or the pane that the
/// caller asks for, scrolled to the top, with the sidebar in view.
/// The window saves no frame for that, the app deletes the frames that its
/// split view saves, and `SettingsSession` rebuilds the view. Settings still
/// open on another screen move to the screen of the panel, at the size they
/// have, and switch to the pane that the caller asks for.
@MainActor
enum SettingsWindow {
    /// The identifier of the Settings window of SwiftUI, and the name under
    /// which AppKit would save its frame.
    static let identifier = "com_apple_SwiftUI_Settings_window"

    /// The name under which AppKit saves the frames of the split view of the
    /// Settings, and whether its sidebar is hidden.
    static let splitViewFramesKey = "NSSplitView Subview Frames \(identifier), SidebarNavigationSplitView"

    /// Asks Settings already open to show the pane in the object of the
    /// notification.
    static let showPaneNotification = Notification.Name("run.mpm.app.showSettingsPane")

    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "mpm-app", category: "settings")

    /// - Parameters:
    ///   - pane: The pane to show, or nil for the first pane of fresh Settings and
    ///     the current pane of Settings already open.
    ///   - screen: The screen of the panel that opens the Settings, or nil for the
    ///     screen under the pointer, where a click in the app menu leaves it. A
    ///     finger does not move the pointer.
    static func present(_ openSettings: OpenSettingsAction, pane: SettingsPane? = nil, on screen: NSScreen? = nil) {
        let wasOpen = window?.isVisible == true
        let pointer = NSEvent.mouseLocation
        let screen = screen ?? NSScreen.screens.first { NSMouseInRect(pointer, $0.frame, false) } ?? NSScreen.main
        if !wasOpen {
            // Before the new view builds its split view, which reads these
            // frames: a sidebar that they mark as hidden would stay hidden,
            // with no button to show it again.
            UserDefaults.standard.removeObject(forKey: splitViewFramesKey)
            SettingsSession.shared.pane = pane ?? .managers
            SettingsSession.shared.generation += 1
        } else if let pane {
            NotificationCenter.default.post(name: showPaneNotification, object: pane)
        }
        // Settings left open on another Space come to the current Space. Without
        // this, the activation moves the screen to the Space of the window.
        let fullScreen = screen.map { showsFullScreenSpace($0) } ?? false
        SettingsSession.shared.isOverFullScreen = fullScreen
        window?.collectionBehavior.insert(.moveToActiveSpace)
        observe()
        if fullScreen {
            NSApp.setActivationPolicy(.accessory)
            window?.collectionBehavior.remove(.fullScreenNone)
            window?.collectionBehavior.insert(.fullScreenAuxiliary)
            // Do not activate mpm here: it would leave the full-screen Space.
            // Until mpm is active, Settings open on another Space can stay there.
            // So they leave the screen first, then open on this one like
            // Settings that the user closed.
            if wasOpen, let window, !window.isOnActiveSpace || window.screen != screen {
                window.orderOut(nil)
                if window.screen != screen {
                    center(window, on: screen)
                }
            }
        } else {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        }
        openSettings()
        // The action creates the window on its way out, so the window is there
        // on the next turn of the run loop.
        DispatchQueue.main.async {
            guard let window else {
                return
            }
            if fullScreen {
                // See `FullScreenCompanion`, which covers macOS 15 and later.
                window.collectionBehavior.remove(.fullScreenNone)
                window.collectionBehavior.insert(.fullScreenAuxiliary)
            }
            window.collectionBehavior.insert(.moveToActiveSpace)
            // SwiftUI creates the window without the resizable style, whatever
            // the `windowResizability` of the scene allows.
            window.styleMask.insert(.resizable)
            // `PaneTitle` replaces the title, which `HiddenWindowTitle` hides
            // from macOS 15.
            if #unavailable(macOS 15) {
                window.titleVisibility = .hidden
            }
            window.setFrameAutosaveName("")
            UserDefaults.standard.removeObject(forKey: "NSWindow Frame \(identifier)")
            if !wasOpen {
                window.setContentSize(SettingsView.idealSize)
                center(window, on: screen)
            } else if let screen, window.screen != screen {
                center(window, on: screen)
            }
            if !fullScreen {
                window.makeKeyAndOrderFront(nil)
            }
            window.orderFrontRegardless()
            if fullScreen {
                activateOverFullScreen()
            }
            // Once macOS has answered the activation.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                logState("Settings opened, already open: \(wasOpen), full screen: \(fullScreen)")
            }
        }
    }

    /// Activates mpm once its Settings stand on the Space of the app in full
    /// screen, and makes them the key window.
    ///
    /// Without the activation, macOS draws their controls gray, like those of a
    /// window in the background, and the app behind gets the keys. But the window
    /// server can take a moment to bring the window to the current Space, and an
    /// activation before that moves the screen to the desktop Space of the window.
    private static func activateOverFullScreen(attempts: Int = 20) {
        guard let window, window.isVisible else {
            return
        }
        guard isOnScreen(window) else {
            guard attempts > 1 else {
                logState("Settings not over the app in full screen")
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                activateOverFullScreen(attempts: attempts - 1)
            }
            return
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private static var window: NSWindow? {
        NSApp.windows.first(where: isSettings)
    }

    private static func isSettings(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue == identifier || window.title.hasSuffix("Settings")
    }

    /// Whether the window server shows `window`, which it does on the current
    /// Space only. `isOnActiveSpace` answers ahead of the window server.
    private static func isOnScreen(_ window: NSWindow) -> Bool {
        let number = CGWindowID(window.windowNumber)
        let list = CGWindowListCopyWindowInfo([.optionIncludingWindow], number) as? [[String: Any]]
        return list?.first?[kCGWindowIsOnscreen as String] as? Bool == true
    }

    /// Whether `screen` shows the Space of an app in full screen. AppKit has no
    /// public way to tell, so this asks the window server through a private part
    /// of CoreGraphics, and answers no where macOS lacks it.
    private static func showsFullScreenSpace(_ screen: NSScreen) -> Bool {
        typealias MainConnection = @convention(c) () -> UInt32
        typealias CopySpaces = @convention(c) (UInt32) -> Unmanaged<CFArray>?
        // `RTLD_DEFAULT`: the images that the app has loaded.
        let loaded = UnsafeMutableRawPointer(bitPattern: -2)
        guard let mainConnection = dlsym(loaded, "CGSMainConnectionID"),
            let copySpaces = dlsym(loaded, "CGSCopyManagedDisplaySpaces"),
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID,
            let uuid = CGDisplayCreateUUIDFromDisplayID(number)?.takeRetainedValue(),
            let display = CFUUIDCreateString(nil, uuid) as String?
        else {
            return false
        }
        let connection = unsafeBitCast(mainConnection, to: MainConnection.self)()
        let spaces = unsafeBitCast(copySpaces, to: CopySpaces.self)(connection)?.takeRetainedValue()
        return FullScreenSpace.isShown(on: display, in: spaces as? [[String: Any]] ?? [])
    }

    /// Watch for the close of the Settings, for the activation of mpm and of
    /// another app, and for another Space or screen under the Settings, from
    /// the first opening of the Settings.
    private static var observers: [NSObjectProtocol] = []

    private static func observe() {
        guard observers.isEmpty else {
            return
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    guard let closing = note.object as? NSWindow, isSettings(closing) else {
                        return
                    }
                    // Once the window has left the screen.
                    DispatchQueue.main.async {
                        settingsDidClose()
                    }
                }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated {
                    becomeAccessoryIfDone()
                }
            },
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: nil) { _ in
                MainActor.assumeIsolated {
                    becomeRegularOnDesktop()
                }
            },
            center.addObserver(forName: NSWindow.didChangeScreenNotification, object: nil, queue: nil) { note in
                MainActor.assumeIsolated {
                    if let moved = note.object as? NSWindow, isSettings(moved) {
                        becomeRegularOnDesktop()
                    }
                }
            },
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: nil
            ) { _ in
                MainActor.assumeIsolated {
                    becomeRegularOnDesktop()
                }
            },
        ]
    }

    /// Gives the focus back to the app whose menu bar shows, when the Settings
    /// of an accessory mpm close: an active accessory app has no menu bar, and
    /// no window left to take the keys. A regular mpm waits for another app: see
    /// `becomeAccessoryIfDone`.
    private static func settingsDidClose() {
        guard window?.isVisible != true, NSApp.activationPolicy() == .accessory else {
            becomeAccessoryIfDone()
            return
        }
        if NSApp.isActive, let app = NSWorkspace.shared.menuBarOwningApplication {
            NSApp.yieldActivation(to: app)
            app.activate(from: .current, options: [])
        }
    }

    /// Makes mpm an accessory app again once the Settings are closed, and not
    /// opened again since, and another app is active: see `SettingsWindow`.
    private static func becomeAccessoryIfDone() {
        if window?.isVisible != true, !NSApp.isActive {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    /// Makes an accessory mpm a regular app again once its Settings show on a
    /// desktop Space, as when they open there. When mpm is active, the Settings
    /// also become the key window: without that, they can keep the gray look of
    /// a window in the background.
    private static func becomeRegularOnDesktop() {
        guard let window, window.isVisible, window.isOnActiveSpace, let screen = window.screen,
            NSApp.activationPolicy() == .accessory, !showsFullScreenSpace(screen)
        else {
            return
        }
        SettingsSession.shared.isOverFullScreen = false
        NSApp.setActivationPolicy(.regular)
        if NSApp.isActive {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
        logState("Settings on a desktop Space")
    }

    /// Writes what decides the look of the Settings to the system log.
    private static func logState(_ event: String) {
        let policy = NSApp.activationPolicy() == .regular ? "regular" : "accessory"
        let space = window?.isOnActiveSpace == true
        let key = window?.isKeyWindow == true
        log.notice(
            "\(event, privacy: .public): mpm is \(policy, privacy: .public), active: \(NSApp.isActive), Settings on the current Space: \(space), key: \(key)"
        )
    }

    /// Centers `window` in the visible part of `screen`, shrunk to fit it.
    private static func center(_ window: NSWindow, on screen: NSScreen?) {
        guard let visible = (screen ?? NSScreen.main)?.visibleFrame else {
            return
        }
        var frame = window.frame
        frame.size.width = min(frame.width, visible.width)
        frame.size.height = min(frame.height, visible.height)
        frame.origin.x = visible.midX - frame.width / 2
        frame.origin.y = visible.midY - frame.height / 2
        window.setFrame(frame, display: true)
    }
}

/// Opens the *About* pane of the Settings from *About mpm* in the app menu,
/// which shows while mpm is a regular app: see `SettingsWindow`. The standard
/// About panel of macOS would show the version and the copyright of the app a
/// second time.
struct AboutCommand: Commands {
    @Environment(\.openSettings) private var openSettings

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About mpm") {
                SettingsWindow.present(openSettings, pane: .about)
            }
        }
    }
}

/// The identity of the Settings view, which grows at each fresh open of the
/// window: SwiftUI then builds the view anew, on its first pane and scrolled to
/// the top.
@MainActor
@Observable
final class SettingsSession {
    static let shared = SettingsSession()

    var generation = 0
    /// The pane that the view opens on when it builds anew.
    var pane = SettingsPane.managers
    /// Whether the Settings stand over an app in full screen.
    var isOverFullScreen = false
}

/// The Settings, built anew at each fresh open: see `SettingsWindow`.
struct SettingsRoot: View {
    var body: some View {
        SettingsView(pane: SettingsSession.shared.pane)
            .id(SettingsSession.shared.generation)
            .modifier(FullScreenCompanion(isOn: SettingsSession.shared.isOverFullScreen))
    }
}

/// Lets the Settings stand over an app in full screen.
///
/// SwiftUI marks the window of Settings as `fullScreenNone`, which keeps it on a
/// desktop Space. It writes that flag again at a change of the size of a pane or
/// of the active app, and the window then leaves the app in full screen. Only
/// this modifier of macOS 15 stops that: on macOS 14, `SettingsWindow` removes
/// the flag at each opening. Elsewhere, the Settings keep the flag, so that their
/// zoom button does not take them to a Space of their own.
private struct FullScreenCompanion: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.windowFullScreenBehavior(isOn ? .enabled : .automatic)
        } else {
            content
        }
    }
}

/// The panes of the sidebar of the Settings, in its order.
enum SettingsPane: String, CaseIterable, Identifiable {
    case managers
    case general
    case upgrades
    case notifications
    case about

    var id: Self {
        self
    }

    var title: String {
        switch self {
        case .managers: "Managers"
        case .general: "General"
        case .upgrades: "Upgrades"
        case .notifications: "Notifications"
        case .about: "About"
        }
    }

    /// The symbol of the pane in the sidebar. *Upgrades* takes a wrench and a
    /// screwdriver, since an up arrow marks a click that installs a new
    /// version: see AGENTS.md.
    var symbol: String {
        switch self {
        case .managers: "shippingbox.fill"
        case .general: "gearshape.fill"
        case .upgrades: "wrench.and.screwdriver.fill"
        case .notifications: "bell.badge.fill"
        case .about: "info.circle.fill"
        }
    }

    /// The color of the tile under the symbol, as System Settings gives each
    /// pane its own.
    var tint: Color {
        switch self {
        case .managers: .brown
        case .general: .gray
        case .upgrades: .indigo
        case .notifications: .red
        case .about: .blue
        }
    }
}

/// Keeps the sidebar of the Settings in view. AppKit hides a sidebar when a
/// drag of its divider passes its narrowest width, and SwiftUI has no setting
/// against that. A sidebar that the app then brings back flickers during the
/// drag, and widens the window by its own width once the drag ends.
///
/// The view sits in the sidebar, finds the split view item of the sidebar
/// above it, and turns off its `canCollapse`. SwiftUI turns it on again at
/// each update of the split view, so the view watches the property and turns
/// it off again each time.
private struct SidebarLock: NSViewRepresentable {
    func makeNSView(context: Context) -> LockView {
        LockView()
    }

    func updateNSView(_ nsView: LockView, context: Context) {}

    final class LockView: NSView {
        private var observation: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observation = nil
            guard window != nil, let item = sidebarItem else {
                return
            }
            item.canCollapse = false
            observation = item.observe(\.canCollapse, options: [.new]) { item, _ in
                MainActor.assumeIsolated {
                    if item.canCollapse {
                        item.canCollapse = false
                    }
                }
            }
        }

        /// The split view item of the sidebar that holds this view.
        private var sidebarItem: NSSplitViewItem? {
            var view = superview
            while let current = view {
                if let split = current as? NSSplitView, let controller = split.delegate as? NSSplitViewController {
                    return controller.splitViewItems.first { $0.behavior == .sidebar }
                }
                view = current.superview
            }
            return nil
        }
    }
}

/// The title of the pane, in the middle of the toolbar of the Settings, in
/// the place of the title of the window. The window of the Settings scene
/// draws its title right of the traffic lights, over the sidebar, where a long
/// title crosses the edge of the sidebar. In the middle of the toolbar, the
/// title stays over the pane.
private struct PaneTitle: ToolbarContent {
    let title: String

    var body: some ToolbarContent {
        // macOS 26 puts each item of a toolbar on a glass capsule, which would
        // make the title look like a button.
        if #available(macOS 26, *) {
            item.sharedBackgroundVisibility(.hidden)
        } else {
            item
        }
    }

    /// The font of the title that AppKit draws in a toolbar on macOS 27.3.
    private var item: some ToolbarContent {
        ToolbarItem(placement: .principal) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
        }
    }
}

/// Gives the window of the Settings the unified toolbar style, which puts
/// `PaneTitle` in the row of the traffic lights. The Settings scene opens its
/// window in the preference style of a window of tabs, which puts the toolbar
/// under the title bar: on macOS 27.3, the two take 88 points, with the
/// traffic lights 44 points down, where the unified style takes 52 points.
/// `windowToolbarStyle(_:)` on the scene leaves the preference style in place.
///
/// The view sets the style as it moves into the window. SwiftUI keeps the
/// style through a change of pane and a resize.
private struct UnifiedToolbar: NSViewRepresentable {
    func makeNSView(context: Context) -> StyleView {
        StyleView()
    }

    func updateNSView(_ nsView: StyleView, context: Context) {}

    final class StyleView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.toolbarStyle = .unified
        }
    }
}

/// Ends the form of a pane under the toolbar on macOS 26, where the toolbar
/// has no background of its own: with the soft edge of the system, the rows
/// that scroll under the toolbar stay readable through the title of the pane.
private struct HardScrollEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.scrollEdgeEffectStyle(.hard, for: .top)
        } else {
            content
        }
    }
}

/// Hides the title of the window, which `PaneTitle` replaces. The window
/// keeps the title for the Window menu and for Mission Control. Below macOS
/// 15, `SettingsWindow` hides it.
private struct HiddenWindowTitle: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) {
            content.toolbar(removing: .title)
        } else {
            content
        }
    }
}

/// Colors the selected segment of a rule: the accent color for a manager that
/// mpm uses, and gray for one that it leaves out. White text reads on this gray
/// in light and in dark, and fades on `.gray`.
///
/// Below macOS 26, a selected segment has no color, and a tint gives the
/// segments another shape, where the selected one is hard to tell in dark.
private struct RuleTint: ViewModifier {
    let used: Bool

    func body(content: Content) -> some View {
        if #available(macOS 26, *) {
            content.tint(used ? nil : Color(white: 0.51))
        } else {
            content
        }
    }
}

/// The symbol of a pane, white on a tile of its color, like the sidebar of
/// System Settings.
private struct PaneIcon: View {
    let pane: SettingsPane

    var body: some View {
        Image(systemName: pane.symbol)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 20, height: 20)
            .background(pane.tint.gradient, in: RoundedRectangle(cornerRadius: 5))
    }
}

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    /// Optional, so that a host without an updater shows the view without its
    /// update controls.
    @Environment(AppUpdater.self) private var updater: AppUpdater?
    @Environment(\.openURL) private var openURL
    @AppStorage(PrefKey.refreshIntervalHours) private var refreshIntervalHours = RefreshInterval.defaultHours
    @AppStorage(PrefKey.groupByManager) private var groupByManager = false
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true
    @AppStorage(PrefKey.upgradeInTerminal) private var upgradeInTerminal = false
    @AppStorage(PrefKey.upgradeIndicator) private var upgradeIndicator = UpgradeIndicator.appDefault
    @AppStorage(PrefKey.menuBarColor) private var menuBarColor = false
    @AppStorage(PrefKey.notifyNewOutdated) private var notifyNewOutdated = false
    @AppStorage(PrefKey.notifyFailedCheck) private var notifyFailedCheck = false
    @AppStorage(PrefKey.notifyFinishedUpgrade) private var notifyFinishedUpgrade = false
    @AppStorage(PrefKey.notifyAppUpdate) private var notifyAppUpdate = false
    @AppStorage(PrefKey.cooldownPolicy) private var cooldownPolicy = CooldownPolicy.appDefault
    @AppStorage(PrefKey.managerPolicy) private var policy = ManagerPolicy.appDefault
    @AppStorage(PrefKey.managersAccepted) private var managersAccepted = ""
    @AppStorage(PrefKey.managersBlocked) private var managersBlocked = ""
    /// The managers that had a rule as the Settings opened. One that mpm does
    /// not find keeps its row after a click on *Default*, so another click can
    /// set its rule again.
    @State private var ruled: Set<String> = []
    /// Whether macOS opens the app at login: see `launchAtLogin`.
    @State private var opensAtLogin = SMAppService.mainApp.status == .enabled
    @State private var selection: SettingsPane?
    /// The columns of the split view: the sidebar and a pane, always.
    @State private var columns = NavigationSplitViewVisibility.all

    /// - Parameter pane: The pane the Settings open on.
    init(pane: SettingsPane = .managers) {
        _selection = State(initialValue: pane)
    }

    /// Size the Settings window opens at: the sidebar, and the form of a pane.
    nonisolated static let idealSize = CGSize(width: 720, height: 640)

    /// Width of the sidebar, which holds the longest name of a pane,
    /// *Notifications*, with room to spare.
    private static let sidebarWidth: CGFloat = 190

    /// The repository of mpm, as `vendor/mpm.json` names it.
    private static let mpmRepository = "https://github.com/kdeldycke/meta-package-manager"

    /// The documentation of the mpm CLI.
    private static let mpmDocumentation = "https://mpm.run/cli"

    var body: some View {
        let pane = selection ?? .managers
        NavigationSplitView(columnVisibility: $columns) {
            List(SettingsPane.allCases, selection: $selection) { pane in
                Label {
                    Text(pane.title)
                } icon: {
                    PaneIcon(pane: pane)
                }
                .tag(pane)
            }
            .background(SidebarLock())
            .toolbar(removing: .sidebarToggle)
            // Like System Settings, a sidebar of fixed width: a drag of the
            // divider moves nothing. After `toolbar(removing:)`, which drops
            // the width of the column when it comes later.
            .navigationSplitViewColumnWidth(Self.sidebarWidth)
        } detail: {
            Form {
                sections(of: pane)
            }
            .formStyle(.grouped)
            .modifier(HardScrollEdge())
            .navigationTitle(pane.title)
            .toolbar {
                PaneTitle(title: pane.title)
            }
            .modifier(HiddenWindowTitle())
            .background(UnifiedToolbar())
        }
        // Like System Settings, the window has no button to show a hidden
        // sidebar. `SidebarLock` keeps a drag of the divider from hiding it:
        // should the sidebar hide anyway, it comes back at once.
        .onChange(of: columns) {
            if columns != .all {
                columns = .all
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: SettingsWindow.showPaneNotification)) { note in
            if let pane = note.object as? SettingsPane {
                selection = pane
            }
        }
        // The narrowest window holds the longest name of a manager, *not found*
        // and the segments, also on macOS 26, whose sidebar floats and takes 8
        // points more.
        .frame(minWidth: 700, idealWidth: Self.idealSize.width, minHeight: 420, idealHeight: Self.idealSize.height)
        .task {
            await store.loadVersion()
        }
        .task {
            await store.loadConfiguration()
        }
        .task {
            ruled = rules.ruled
            await store.loadManagersInventory()
        }
        // System Settings can turn the notifications and the login item of the
        // app on or off while the Settings stay open.
        .task {
            await store.notifier.refreshAuthorization()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            opensAtLogin = SMAppService.mainApp.status == .enabled
            Task {
                await store.notifier.refreshAuthorization()
            }
        }
    }

    /// The interval between two automatic checks, as the app waits it: the
    /// picker shows a stored value shorter than the shortest preset as that
    /// preset.
    private var refreshInterval: Binding<Double> {
        Binding(
            get: {
                RefreshInterval.hours(stored: refreshIntervalHours)
            },
            set: { hours in
                refreshIntervalHours = hours
            }
        )
    }

    /// The login item of the app. A click registers it or removes it, then the
    /// switch shows what macOS answers: the registration of an unbundled
    /// `swift run` build fails.
    private var launchAtLogin: Binding<Bool> {
        Binding(
            get: {
                opensAtLogin
            },
            set: { enabled in
                if enabled {
                    try? SMAppService.mainApp.register()
                } else {
                    try? SMAppService.mainApp.unregister()
                }
                opensAtLogin = SMAppService.mainApp.status == .enabled
            }
        )
    }

    /// The sections of one pane. Only those of *General* have a header: the
    /// title of the window names the pane, and the icon of the app heads
    /// *About*.
    @ViewBuilder
    private func sections(of pane: SettingsPane) -> some View {
        switch pane {
        case .managers:
            policySection
            managersSection
        case .general:
            Section("Refresh") {
                Picker("Check every", selection: refreshInterval) {
                    ForEach(RefreshInterval.choices(stored: refreshIntervalHours), id: \.self) { hours in
                        Text(RefreshInterval.label(hours: hours))
                            .tag(hours)
                    }
                }
            }
            Section("Layout") {
                Toggle("Group packages by manager", isOn: $groupByManager)
                Toggle("Align versions in a table", isOn: $tableRendering)
            }
            Section("Menu bar") {
                Picker("Icon during an upgrade", selection: $upgradeIndicator) {
                    Text("Spinner").tag(UpgradeIndicator.spinner)
                    Text("Hourglass").tag(UpgradeIndicator.hourglass)
                }
                Toggle(isOn: $menuBarColor) {
                    Text("Show the states that need attention in color")
                    Text(
                        "The box takes the accent color when packages are outdated, and the triangle of an error turns yellow."
                    )
                }
            }
            Section("System") {
                Toggle("Launch at login", isOn: launchAtLogin)
            }
        case .upgrades:
            upgradesSection
        case .notifications:
            notificationsSection
        case .about:
            Section {
            } header: {
                aboutHeader
            }
            // Only a bundle that reads the update feed checks for updates.
            if let updater, updater.isAvailable {
                updatesSection(updater)
            }
            diagnosticsSection
        }
    }

    // MARK: Notifications.

    private var notificationsSection: some View {
        Section {
            notificationToggle(
                $notifyNewOutdated,
                "New outdated packages",
                "A check finds packages that the check before it did not list."
            )
            notificationToggle(
                $notifyFailedCheck,
                "Failed checks",
                "A check fails with a new error, or a manager starts to fail."
            )
            notificationToggle(
                $notifyFinishedUpgrade,
                "Finished upgrades",
                "An upgrade that runs in the panel ends. The notification gives its outcome."
            )
            // Only a bundle that reads the update feed finds updates.
            if let updater, updater.isAvailable {
                notificationToggle(
                    $notifyAppUpdate,
                    "Updates of mpm.app",
                    "The panel offers a new version of mpm.app, and no alert opens for it."
                )
            }
            if store.notifier.isDenied,
                notifyNewOutdated || notifyFailedCheck || notifyFinishedUpgrade || notifyAppUpdate
            {
                LabeledContent {
                    if let url = store.notifier.settingsURL {
                        Button("Open System Settings") {
                            openURL(url)
                        }
                        .touchTarget { openURL(url) }
                    }
                } label: {
                    Text("macOS shows no notification of mpm")
                    Text("Allow the notifications of mpm in System Settings.")
                }
            }
        }
    }

    /// The switch of one notification. macOS asks the user for the right
    /// to notify when the first switch turns on.
    private func notificationToggle(_ isOn: Binding<Bool>, _ title: String, _ description: String) -> some View {
        Toggle(isOn: isOn) {
            Text(title)
            Text(description)
        }
        .onChange(of: isOn.wrappedValue) {
            if isOn.wrappedValue {
                Task {
                    await store.notifier.requestAuthorization()
                }
            }
        }
    }

    // MARK: Upgrades.

    // A second text in a label shows as the description of its option, in the
    // row of that option.
    private var upgradesSection: some View {
        Section {
            Picker(selection: $upgradeInTerminal) {
                Text("In the panel").tag(false)
                Text("In a terminal").tag(true)
            } label: {
                Text("Run an upgrade")
                Text(
                    "Hold Option while you click an upgrade to run it the other way, "
                        + "or pick the place in its shortcut menu."
                )
            }
            Picker(selection: $cooldownPolicy) {
                Text("Best effort").tag(CooldownPolicy.bestEffort)
                Text("Enforce").tag(CooldownPolicy.enforce)
                Text("Off").tag(CooldownPolicy.off)
                Text("From the mpm configuration").tag(CooldownPolicy.configuration)
            } label: {
                HStack(spacing: 6) {
                    Text("Cooldown policy")
                    iconLink("info.circle", to: Self.cooldownPage, help: "The cooldown page of the mpm documentation")
                }
                Text(
                    "The mpm cooldown holds back releases younger than the period of its configuration. "
                        + "Some managers cannot enforce it: Best effort upgrades them anyway, and Enforce skips them. "
                        + "Off ignores the period."
                )
            }
            configurationRow
        }
    }

    // MARK: mpm configuration.

    /// The configuration file that mpm reads, with shortcuts to it, or where
    /// mpm looks for one.
    @ViewBuilder
    private var configurationRow: some View {
        LabeledContent {
            if let configuration = store.mpmConfiguration {
                if let file = configuration.file {
                    // The touch areas of the buttons stay off the path, which
                    // takes clicks to select its text.
                    HStack(alignment: .firstTextBaseline, spacing: TouchTarget.spacing) {
                        Text((file.path as NSString).abbreviatingWithTildeInPath)
                            .multilineTextAlignment(.trailing)
                            .textSelection(.enabled)
                        HStack(spacing: TouchTarget.spacing) {
                            iconButton("doc.text", help: "Open \(file.lastPathComponent)") {
                                NSWorkspace.shared.open(file)
                            }
                            iconButton("folder", help: "Show in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([file])
                            }
                        }
                    }
                } else if let folder = configuration.searchFolder {
                    Text("None in \((folder.path as NSString).abbreviatingWithTildeInPath)")
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                } else {
                    Text("None")
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Unknown")
                    .foregroundStyle(.secondary)
            }
        } label: {
            HStack(spacing: 6) {
                Text("mpm configuration")
                iconLink(
                    "info.circle", to: Self.configurationPage, help: "The configuration page of the mpm documentation"
                )
            }
        }
    }

    // MARK: Updates of the app.

    private func updatesSection(_ updater: AppUpdater) -> some View {
        Section {
            Toggle(
                "Check for updates automatically",
                isOn: Binding(
                    get: {
                        updater.automaticallyChecksForUpdates
                    },
                    set: { enabled in
                        updater.automaticallyChecksForUpdates = enabled
                    }
                )
            )
            Toggle(
                "Download and install updates automatically",
                isOn: Binding(
                    get: {
                        updater.automaticallyDownloadsUpdates
                    },
                    set: { enabled in
                        updater.automaticallyDownloadsUpdates = enabled
                    }
                )
            )
            .disabled(!updater.allowsAutomaticUpdates)
            Button("Check for Updates…", action: updater.checkForUpdates)
                .touchTarget(perform: updater.checkForUpdates)
                .disabled(!updater.canCheckForUpdates)
        }
    }

    /// Where the mpm documentation describes its configuration file.
    private static let configurationPage = URL(string: "\(mpmDocumentation)/configuration/")!

    /// Where the mpm documentation describes the release-age cooldown.
    private static let cooldownPage = URL(string: "\(mpmDocumentation)/cooldown/")!

    // MARK: Manager selection.

    /// The default policy, in a group of its own: it shows, and takes a change,
    /// while mpm still lists the managers.
    private var policySection: some View {
        Section {
            Picker(selection: $policy) {
                Text("Accept all").tag(ManagerPolicy.acceptAll)
                Text("Block all").tag(ManagerPolicy.blockAll)
            } label: {
                Text("Default policy")
                Text(
                    policy == .acceptAll
                        ? "mpm accepts new managers that it finds later."
                        : "mpm blocks new managers that it finds later."
                )
            }
            .pickerStyle(.segmented)
            .modifier(RuleTint(used: policy == .acceptAll))
        }
    }

    private var managersSection: some View {
        Section {
            if store.managersInventory.isEmpty, let failure = store.managersInventoryError {
                // At the size of the text of a pane, the triangle takes the width
                // of an icon.
                CommandFailureView(
                    title: "mpm failed to list the managers", failure: failure,
                    markWidth: PackageRowLabel.iconWidth
                )
            } else if store.managersInventory.isEmpty {
                HStack(spacing: 8) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Loading manager inventory…")
                        .foregroundStyle(.secondary)
                }
            } else {
                rulesButtons
                ForEach(listed) { manager in
                    managerRow(manager)
                }
            }
        }
    }

    /// The managers of the list: the ones that mpm finds, then the ones that
    /// show for their rule alone.
    private var listed: [ManagerInfo] {
        ManagerInfo.listed(in: store.managersInventory, ruled: ruled)
    }

    /// The buttons that change the rule of each manager at once. A manager found
    /// later gets none from them: it follows the default policy.
    private var rulesButtons: some View {
        let ids = listed.map(\.id)
        return HStack {
            rulesButton(
                "Select All", rules.setting(ids, to: .accept),
                help: "Put each manager of the list on Accept"
            )
            rulesButton(
                "Select None", rules.setting(ids, to: .block),
                help: "Put each manager of the list on Block"
            )
            rulesButton(
                "Revert to Default", ManagerRules(policy: policy),
                help: "Let each manager follow the default policy"
            )
        }
    }

    private func rulesButton(_ title: String, _ changed: ManagerRules, help: String) -> some View {
        let apply = {
            rules = changed
        }
        return Button(title, action: apply)
            .touchTarget(perform: apply)
            .disabled(changed == rules)
            .help(help)
    }

    /// Height that the segments of a manager take above and under the line of
    /// their row, in points. The row of a plain `Picker` leaves it out: without
    /// this, the rows of the table are taller than the ones of the other panes.
    private static let segmentOverhang: CGFloat = 3.5

    /// One line of the table: a manager, its version, and a segment for each
    /// rule. The name and the segment of a manager that mpm does not use are
    /// gray, whether a rule or the default policy blocks it, or mpm does not
    /// find it.
    private func managerRow(_ manager: ManagerInfo) -> some View {
        let used = manager.available && rules.uses(manager.id)
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(manager.name)
                    .foregroundStyle(used ? .primary : .secondary)
                // The documentation has no page for an ID that mpm does not know.
                if manager.supported {
                    iconLink(
                        "info.circle", to: Self.managerPage(manager.id),
                        help: "The \(manager.name) page of the mpm documentation"
                    )
                }
            }
            .fixedSize()
            // A version too long for the room left ends on an ellipsis.
            Text(manager.available ? (manager.version ?? "") : "not found")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Picker(manager.name, selection: ruleBinding(manager.id)) {
                Text("Default").tag(ManagerRule.followPolicy)
                Text("Accept").tag(ManagerRule.accept)
                Text("Block").tag(ManagerRule.block)
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .fixedSize()
            .modifier(RuleTint(used: used))
            .padding(.vertical, -Self.segmentOverhang)
        }
    }

    private var rules: ManagerRules {
        get {
            ManagerRules(policy: policy, accepted: managersAccepted, blocked: managersBlocked)
        }
        nonmutating set {
            managersAccepted = ManagerRules.list(of: newValue.accepted)
            managersBlocked = ManagerRules.list(of: newValue.blocked)
        }
    }

    private func ruleBinding(_ id: String) -> Binding<ManagerRule> {
        Binding(
            get: {
                rules[id]
            },
            set: { rule in
                rules[id] = rule
            }
        )
    }

    // MARK: About.

    /// The head of *About*, like the About window of an app: the icon, the name
    /// and the version of the app, then its pages.
    private var aboutHeader: some View {
        VStack(spacing: 8) {
            // A program outside a bundle, like a `swift run` build, gets the
            // generic icon of macOS.
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: Self.iconSize, height: Self.iconSize)
                .accessibilityHidden(true)
            Text(verbatim: "mpm.app")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.primary)
            // Lines of links, apart enough for the touch areas of one line to
            // stay off the links of the other.
            VStack(spacing: TouchTarget.spacing) {
                // The gap between two small controls, also between the
                // version and the first link, so the three space evenly.
                HStack(spacing: TouchTarget.spacing) {
                    Text("Version \(AppVersion.current)")
                        .foregroundStyle(.secondary)
                    iconLink(
                        Self.changelogSymbol, to: AppVersion.changelogURL,
                        help: "Changelog of mpm.app \(AppVersion.current)"
                    )
                    iconLink(
                        "tag", to: AppVersion.releaseURL,
                        help: AppVersion.isRelease
                            ? "GitHub release of mpm.app \(AppVersion.current)"
                            : "GitHub releases of mpm.app"
                    )
                }
                HStack(spacing: 8) {
                    textLink("Website", to: Self.website)
                    linkSeparator
                    textLink("Documentation", to: Self.documentation)
                    linkSeparator
                    textLink("Source code", to: AppVersion.sourceURL)
                    linkSeparator
                    textLink("License", to: AppVersion.licenseURL)
                }
            }
        }
        .font(.body)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 8)
    }

    /// Side of the app icon at the head of *About*, in points.
    private static let iconSize: CGFloat = 96

    /// The landing page of mpm and of its apps.
    private static let website = URL(string: "https://mpm.run/")!

    /// The documentation of mpm.app: the `Documentation` URL of
    /// `pyproject.toml`.
    private static let documentation = URL(string: "https://mpm.run/app/")!

    // MARK: Diagnostics.

    /// The mpm that the app runs, with its version, then the copyright notice
    /// of the app.
    private var diagnosticsSection: some View {
        Section {
            mpmVersionRow
            binaryRow
        } footer: {
            Text(AppVersion.copyright)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    private var mpmVersionRow: some View {
        LabeledContent("mpm CLI version") {
            // The same gap between the version and each link: see the
            // header of the pane.
            HStack(spacing: TouchTarget.spacing) {
                Text(store.mpmVersion ?? "unknown")
                if let version = store.mpmVersion {
                    iconLink(
                        Self.changelogSymbol, to: Self.changelogURL(version), help: "Changelog of mpm \(version)"
                    )
                    iconLink("tag", to: Self.releaseURL(version), help: "GitHub release of mpm \(version)")
                }
            }
        }
    }

    private var binaryRow: some View {
        LabeledContent("mpm CLI binary") {
            // The touch area of the button stays off the path, like the ones
            // of the configuration file.
            HStack(alignment: .firstTextBaseline, spacing: TouchTarget.spacing) {
                // Written from `~` like the configuration file above.
                Text(store.binaryPath.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? "not found")
                    .multilineTextAlignment(.trailing)
                    .textSelection(.enabled)
                if let path = store.binaryPath {
                    iconButton("folder", help: "Show in Finder") {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    }
                }
            }
        }
    }

    // MARK: Small controls.

    /// A link drawn as a symbol, with the touch area of the guidelines.
    private func iconLink(_ symbol: String, to url: URL, help: String) -> some View {
        Link(destination: url) {
            Image(systemName: symbol)
        }
        .touchTarget { openURL(url) }
        .help(help)
        .accessibilityLabel(help)
    }

    /// The dot between two links of a line.
    private var linkSeparator: some View {
        Text(verbatim: "·")
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    /// A link drawn as its title, with the touch area of the guidelines.
    private func textLink(_ title: String, to url: URL) -> some View {
        Link(title, destination: url)
            .touchTarget { openURL(url) }
    }

    /// A button drawn as a symbol, with the touch area of the guidelines.
    private func iconButton(_ symbol: String, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(.borderless)
        .touchTarget(perform: action)
        .help(help)
        .accessibilityLabel(help)
    }

    // MARK: Links.

    /// The symbol of a link to a changelog: a list of changes. `doc.text`
    /// opens a file, like the configuration of mpm: see AGENTS.md.
    private static let changelogSymbol = "list.bullet.rectangle"

    /// The entry of a release in the changelog of the mpm documentation, which
    /// anchors each release on its version: `#v8-3-1` for `8.3.1`.
    private static func changelogURL(_ version: String) -> URL {
        let anchor = "v" + version.replacingOccurrences(of: ".", with: "-")
        return URL(string: "\(mpmDocumentation)/changelog/#\(anchor)") ?? URL(fileURLWithPath: "/")
    }

    private static func releaseURL(_ version: String) -> URL {
        URL(string: "\(mpmRepository)/releases/tag/v\(version)") ?? URL(fileURLWithPath: "/")
    }

    /// The page of a manager in the mpm documentation, which links to the
    /// manager's own homepage.
    private static func managerPage(_ managerID: String) -> URL {
        URL(string: "\(mpmDocumentation)/managers/\(managerID)/") ?? URL(fileURLWithPath: "/")
    }
}
