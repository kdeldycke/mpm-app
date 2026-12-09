import AppKit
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

    /// The version that a scheduled check found, until the user looks at it.
    ///
    /// mpm.app has no Dock icon, so an alert that Sparkle opens behind the
    /// windows of other apps can go unseen. When Sparkle cannot open its alert
    /// in focus, the panel shows this version instead, which Sparkle calls a
    /// gentle reminder.
    fileprivate(set) var pendingVersion: String?

    @ObservationIgnored fileprivate let store: AppStore

    #if canImport(Sparkle)
    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    /// Sparkle holds its delegates weakly.
    @ObservationIgnored private var delegate: SparkleDelegate?
    @ObservationIgnored private var canCheckObservation: NSKeyValueObservation?
    #else
    /// What the switch of the automatic checks holds in a build without Sparkle.
    @ObservationIgnored private var automaticChecksWithoutSparkle = false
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
        self.delegate = delegate
        self.controller = controller
        isAvailable = true
        #endif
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

    #if !canImport(Sparkle)
    /// Shows the update controls in a build without Sparkle, as a release
    /// shows them: automatic checks on, as the `Info.plist` of
    /// `tools/package.sh` sets them, and the button ready.
    ///
    /// The renderers of `tools/` call it to draw the Settings of a release.
    /// Neither control does anything in such a build.
    func showControlsWithoutSparkle() {
        isAvailable = true
        canCheckForUpdates = true
        automaticallyChecksForUpdates = true
    }
    #endif

    /// Checks the feed now and shows the result, or brings the alert of an
    /// update already found to the front.
    func checkForUpdates() {
        #if canImport(Sparkle)
        controller?.checkForUpdates(nil)
        #endif
    }

    /// Runs `action` once no upgrade runs, in the panel or in Terminal.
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

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool,
        forUpdate update: SUAppcastItem,
        state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate else {
            return
        }
        let version = update.displayVersionString
        MainActor.assumeIsolated {
            owner?.pendingVersion = version
        }
    }

    func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        MainActor.assumeIsolated {
            owner?.pendingVersion = nil
        }
    }

    func standardUserDriverWillFinishUpdateSession() {
        MainActor.assumeIsolated {
            owner?.pendingVersion = nil
        }
    }
}
#endif
