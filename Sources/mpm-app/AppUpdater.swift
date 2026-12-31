import AppKit
import MPMKit
import Observation

#if canImport(Sparkle)
import Sparkle
#endif

/// Updates mpm.app in place with Sparkle.
///
/// The updater runs only in a bundle whose `Info.plist` holds `SUFeedURL` and
/// `SUPublicEDKey`, which `tools/package.sh` writes. A `swift run` build has no
/// `Info.plist`, and there Sparkle would open its *updater failed to start*
/// alert at launch.
///
/// The renderers of `tools/` compile the sources of the app with plain
/// `swiftc`, which cannot import Sparkle. In that build the updater is not
/// available, and the views that read it show no update control, unless a
/// renderer calls `showControlsWithoutSparkle()`.
@MainActor
@Observable
final class AppUpdater {
    /// Whether this build updates itself.
    private(set) var isAvailable = false

    /// Whether a check can start now: Sparkle runs one check at a time.
    fileprivate(set) var canCheckForUpdates = false

    /// Whether the switch of automatic downloads applies: Sparkle downloads
    /// updates on its own only while it checks for them on its own.
    fileprivate(set) var allowsAutomaticUpdates = false

    /// The update that the panel offers, until the user installs or skips it:
    /// see `PendingUpdate`.
    ///
    /// mpm.app has no Dock icon unless its Settings are open, so an alert that
    /// Sparkle opens behind the windows of other apps can go unseen. When
    /// Sparkle cannot open its alert in focus, the panel shows the update
    /// instead, which Sparkle calls a gentle reminder.
    fileprivate(set) var pendingUpdate: PendingUpdate?

    /// The version of the running app, which the update row of the panel shows
    /// before the new one.
    fileprivate(set) var installedVersion = AppVersion.current

    @ObservationIgnored fileprivate let store: AppStore

    #if canImport(Sparkle)
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    /// Sparkle holds its delegates weakly.
    @ObservationIgnored private var delegate: SparkleDelegate?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    @ObservationIgnored private var allowsAutomaticObservation: NSKeyValueObservation?
    #else
    /// What the switch of the automatic checks holds in a build without Sparkle.
    @ObservationIgnored private var automaticChecksWithoutSparkle = false
    /// What the switch of the automatic downloads holds in a build without
    /// Sparkle.
    @ObservationIgnored private var automaticDownloadsWithoutSparkle = false
    #endif

    init(store: AppStore) {
        self.store = store
        #if canImport(Sparkle)
        let info = Bundle.main.infoDictionary ?? [:]
        guard info["SUFeedURL"] != nil, info["SUPublicEDKey"] != nil else {
            return
        }
        let delegate = SparkleDelegate(owner: self)
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: delegate,
            userDriverDelegate: delegate
        )
        canCheckObservation = controller.updater.observe(
            \.canCheckForUpdates,
            options: [.initial, .new]
        ) { [weak self] updater, _ in
            MainActor.assumeIsolated {
                self?.canCheckForUpdates = updater.canCheckForUpdates
            }
        }
        allowsAutomaticObservation = controller.updater.observe(
            \.allowsAutomaticUpdates,
            options: [.initial, .new]
        ) { [weak self] updater, _ in
            MainActor.assumeIsolated {
                self?.allowsAutomaticUpdates = updater.allowsAutomaticUpdates
            }
        }
        self.delegate = delegate
        self.controller = controller
        isAvailable = true
        // A click on the notification of an update opens the alert of Sparkle.
        store.notifier.onActivateUpdate = { [weak self] in
            self?.checkForUpdates()
        }
        restorePendingUpdate(runningBuild: info["CFBundleVersion"] as? String ?? "")
        #endif
    }

    #if canImport(Sparkle)
    /// Offers again the update that an earlier launch saved, while it is
    /// newer than the running app.
    private func restorePendingUpdate(runningBuild: String) {
        let saved = UserDefaults.standard.dictionary(forKey: PrefKey.pendingUpdate)
            .flatMap(PendingUpdate.init(dictionary:))
        pendingUpdate = PendingUpdate.restored(saved, runningBuild: runningBuild) { build, other in
            SUStandardVersionComparator.default.compareVersion(build, toVersion: other) == .orderedDescending
        }
        if pendingUpdate == nil {
            UserDefaults.standard.removeObject(forKey: PrefKey.pendingUpdate)
        }
    }
    #endif

    /// Updates the offer of the panel after what Sparkle reports, and saves it
    /// for the next launch.
    fileprivate func record(_ event: PendingUpdate.Event) {
        pendingUpdate = PendingUpdate.offered(after: event)
        if let pendingUpdate {
            UserDefaults.standard.set(pendingUpdate.dictionary, forKey: PrefKey.pendingUpdate)
        } else {
            UserDefaults.standard.removeObject(forKey: PrefKey.pendingUpdate)
        }
        if case .reminded(let update) = event {
            announce(update)
        }
    }

    /// Notifies an update that the panel offers in place of the alert of
    /// Sparkle, once per build. The alert itself needs no notification.
    private func announce(_ update: PendingUpdate) {
        let defaults = UserDefaults.standard
        guard defaults.string(forKey: PrefKey.notifiedUpdateBuild) != update.build,
            store.notifier.post(.appUpdate, NotificationText.appUpdate(version: update.version))
        else {
            return
        }
        defaults.set(update.build, forKey: PrefKey.notifiedUpdateBuild)
    }

    /// Whether Sparkle checks the feed on its own schedule. Sparkle keeps the
    /// choice in the defaults of the app.
    var automaticallyChecksForUpdates: Bool {
        get {
            access(keyPath: \.automaticallyChecksForUpdates)
            #if canImport(Sparkle)
            return controller?.updater.automaticallyChecksForUpdates ?? false
            #else
            return automaticChecksWithoutSparkle
            #endif
        }
        set {
            withMutation(keyPath: \.automaticallyChecksForUpdates) {
                #if canImport(Sparkle)
                controller?.updater.automaticallyChecksForUpdates = newValue
                #else
                automaticChecksWithoutSparkle = newValue
                #endif
            }
        }
    }

    /// Whether Sparkle downloads an update in the background, and installs it
    /// when the app quits. Sparkle keeps the choice in the defaults of the app,
    /// and keeps it off by default.
    var automaticallyDownloadsUpdates: Bool {
        get {
            access(keyPath: \.automaticallyDownloadsUpdates)
            #if canImport(Sparkle)
            return controller?.updater.automaticallyDownloadsUpdates ?? false
            #else
            return automaticDownloadsWithoutSparkle
            #endif
        }
        set {
            withMutation(keyPath: \.automaticallyDownloadsUpdates) {
                #if canImport(Sparkle)
                controller?.updater.automaticallyDownloadsUpdates = newValue
                #else
                automaticDownloadsWithoutSparkle = newValue
                #endif
            }
        }
    }

    #if !canImport(Sparkle)
    /// Shows the update controls in a build without Sparkle, as a release
    /// shows them: automatic checks on, as the `Info.plist` of
    /// `tools/package.sh` sets them, automatic downloads off, and the button
    /// ready.
    ///
    /// The renderers of `tools/` call it to draw the Settings of a release.
    /// No control does anything in such a build.
    func showControlsWithoutSparkle() {
        isAvailable = true
        canCheckForUpdates = true
        automaticallyChecksForUpdates = true
        allowsAutomaticUpdates = true
    }

    /// Shows the update row of the panel in a build without Sparkle, as a
    /// release shows it while an update waits.
    ///
    /// The renderers of `tools/` call it to draw the panel of the tutorial,
    /// with a fixed installed version, so the picture does not change with
    /// each release. A click on the row does nothing in such a build.
    func showPendingUpdateWithoutSparkle(_ update: PendingUpdate, installedVersion: String) {
        isAvailable = true
        pendingUpdate = update
        self.installedVersion = installedVersion
    }
    #endif

    /// Checks the feed now and shows the result, or brings the alert of an
    /// update already found to the front.
    func checkForUpdates() {
        #if canImport(Sparkle)
        controller?.checkForUpdates(nil)
        #endif
    }

    /// Runs `action` once no upgrade runs, in the panel or in a terminal.
    fileprivate func whenIdle(_ action: @escaping () -> Void) {
        guard store.isUpgradingAnything else {
            action()
            return
        }
        withObservationTracking {
            _ = store.isUpgradingAnything
        } onChange: { [weak self] in
            // The change has not landed yet when this runs: read it again on
            // the next turn of the main actor.
            Task { @MainActor in
                self?.whenIdle(action)
            }
        }
    }
}

#if canImport(Sparkle)
/// Receives the calls of Sparkle for an `AppUpdater`.
private final class SparkleDelegate: NSObject {
    private weak var owner: AppUpdater?

    init(owner: AppUpdater) {
        self.owner = owner
    }
}

extension SparkleDelegate: SPUUpdaterDelegate {
    /// A relaunch quits the app, which ends an upgrade that runs in the panel.
    /// Sparkle relaunches once no upgrade runs.
    func updater(
        _ updater: SPUUpdater,
        shouldPostponeRelaunchForUpdate item: SUAppcastItem,
        untilInvokingBlock installHandler: @escaping () -> Void
    ) -> Bool {
        guard let owner, owner.store.isUpgradingAnything else {
            return false
        }
        owner.whenIdle(installHandler)
        return true
    }

    /// Sparkle calls this for each check that finds an update, scheduled or
    /// started by the user.
    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let update = PendingUpdate(item)
        let automaticDownloads = updater.automaticallyDownloadsUpdates
        MainActor.assumeIsolated {
            owner?.record(.found(update, automaticDownloads: automaticDownloads))
        }
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        MainActor.assumeIsolated {
            owner?.record(.notFound)
        }
    }

    func updater(
        _ updater: SPUUpdater,
        userDidMake choice: SPUUserUpdateChoice,
        forUpdate updateItem: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        let event: PendingUpdate.Event
        switch choice {
        case .install:
            event = .installing
        case .skip:
            event = .skipped
        case .dismiss:
            event = .dismissed(PendingUpdate(updateItem))
        @unknown default:
            return
        }
        MainActor.assumeIsolated {
            owner?.record(event)
        }
    }
}

extension PendingUpdate {
    init(_ item: SUAppcastItem) {
        self.init(version: item.displayVersionString, build: item.versionString)
    }
}

extension SparkleDelegate: SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool {
        true
    }

    /// Sparkle opens its alert only when it can open it in focus, like right
    /// after launch. Otherwise the panel shows the update.
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem,
        andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }

    /// Sparkle shows an update to the user, and the panel offers it when the
    /// alert cannot open in focus. With automatic downloads on, this is how
    /// Sparkle reminds the user of an update that waits too long for the app
    /// to quit.
    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate else {
            return
        }
        let reminded = PendingUpdate(update)
        MainActor.assumeIsolated {
            owner?.record(.reminded(reminded))
        }
    }
}
#endif
