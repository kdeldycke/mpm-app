import Foundation
import MPMKit
import Observation
import UserNotifications

/// Posts the notifications of the app, each behind its switch in the
/// *Notifications* pane of the Settings.
///
/// macOS ties the notifications to an app bundle. `UNUserNotificationCenter`
/// stops the process where there is none, like in a `swift run` build and in
/// the renderers of `tools/`. There the notifier posts nothing, and the
/// switches of the Settings only keep their value.
@MainActor
@Observable
final class Notifier {
    /// The events that the app can notify. The raw value identifies the
    /// notification: a new one replaces the one of the same event in
    /// Notification Center.
    enum Event: String {
        case appUpdate
        case failedCheck
        case finishedUpgrade
        case newOutdated

        /// The key of the switch of the event.
        var prefKey: String {
            switch self {
            case .appUpdate:
                PrefKey.notifyAppUpdate
            case .failedCheck:
                PrefKey.notifyFailedCheck
            case .finishedUpgrade:
                PrefKey.notifyFinishedUpgrade
            case .newOutdated:
                PrefKey.notifyNewOutdated
            }
        }
    }

    /// Whether this build runs from an app bundle, which can post
    /// notifications.
    let isAvailable = Bundle.main.bundleIdentifier != nil && Bundle.main.bundleURL.pathExtension == "app"

    /// Whether the user refused the notifications of the app, at the prompt
    /// of macOS or in System Settings.
    private(set) var isDenied = false

    /// What a click on the notification of an update does.
    @ObservationIgnored var onActivateUpdate: (() -> Void)?

    /// The center holds its delegate weakly. The delegate must be in place
    /// before the app finishes its launch, to get the click on a notification
    /// that launched the app.
    @ObservationIgnored private var delegate: NotificationDelegate?

    init() {
        guard let center else {
            return
        }
        let delegate = NotificationDelegate(owner: self)
        center.delegate = delegate
        self.delegate = delegate
    }

    private var center: UNUserNotificationCenter? {
        isAvailable ? .current() : nil
    }

    /// The *Notifications* page of System Settings, at the entry of the app.
    var settingsURL: URL? {
        guard let id = Bundle.main.bundleIdentifier else {
            return nil
        }
        return URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)")
    }

    /// Asks macOS for the right to post notifications: a switch of the
    /// Settings asks when it turns on. macOS prompts the user the first time
    /// only, and answers from the choice of the user after that.
    func requestAuthorization() async {
        guard let center else {
            return
        }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        await refreshAuthorization()
    }

    /// Reads again whether the user allows the notifications of the app,
    /// which System Settings can change at any time.
    func refreshAuthorization() async {
        guard let center else {
            return
        }
        isDenied = await center.notificationSettings().authorizationStatus == .denied
    }

    /// Posts `text` for `event`, when the switch of the event is on.
    ///
    /// - Returns: Whether the app asked macOS to show the notification. macOS
    ///   drops it when the user refused the notifications of the app.
    @discardableResult
    func post(_ event: Event, _ text: NotificationText?) -> Bool {
        guard let text, let center, UserDefaults.standard.bool(forKey: event.prefKey) else {
            return false
        }
        let content = UNMutableNotificationContent()
        content.title = text.title
        content.body = text.body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: event.rawValue, content: content, trigger: nil))
        return true
    }

    fileprivate func activate(_ identifier: String) {
        if identifier == Event.appUpdate.rawValue {
            onActivateUpdate?()
        }
    }
}

/// Receives the calls of `UNUserNotificationCenter` for a `Notifier`, on a
/// queue of its own.
private final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    private weak var owner: Notifier?

    init(owner: Notifier) {
        self.owner = owner
    }

    /// Shows the notification also while the panel or the Settings are open:
    /// by default macOS shows none for the app in front.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let identifier = response.notification.request.identifier
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier, let owner {
            Task { @MainActor in
                owner.activate(identifier)
            }
        }
        completionHandler()
    }
}
