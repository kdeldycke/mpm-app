// TEMPORARY probe program, to be deleted with .github/workflows/notifications-probe.yaml once that workflow
// answers whether a hosted macOS runner shows the notification banners of mpm.app.
//
// tools/notifications_probe.py compiles this file with the sources of the app into one module, the way
// tools/panel_screenshots_update.py builds its renderer. It then copies the program into bundles that carry the
// icon of the app, one of them with its bundle ID. Each notification goes through the `Notifier` of the app, with
// a text that the builders of `NotificationText` make from the sample data of `probeVariants()`.
//
// Each subcommand prints one line per fact: a first word, then `key=value` pairs, for the gates of the workflow.
// The subcommands that reach Notification Center run on a hosted runner only: on a Mac they would post on the
// screen of its user, or ask for a permission.

import AppKit
import CoreGraphics
import Foundation
import UserNotifications

let probeOutputLock = NSLock()

/// Writes one line on the standard output at once. The output goes to a file, and the driver can stop the
/// process at any time: buffered lines would be lost.
func say(_ line: String) {
    probeOutputLock.lock()
    defer { probeOutputLock.unlock() }
    FileHandle.standardOutput.write(Data((line + "\n").utf8))
}

/// A value that a callback on another queue hands to the main thread.
final class ProbeBox<Value>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Value?

    func set(_ value: Value) {
        lock.lock()
        stored = value
        lock.unlock()
    }

    var value: Value? {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

/// Turns the main run loop until `done` holds, for `timeout` seconds at most, like the renderer of
/// tools/panel_snapshot.swift.
///
/// - Returns: Whether `done` held in time.
@MainActor
func probeTurn(for timeout: TimeInterval, until done: () -> Bool) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while !done() {
        guard Date() < deadline else {
            return false
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }
    return true
}

func probeSeconds(since start: Date) -> String {
    String(format: "%.2f", Date().timeIntervalSince(start))
}

/// A rectangle as `screencapture -R` takes it: `x,y,width,height` in points, from the top left of the main
/// display.
func probeRect(_ rect: CGRect) -> String {
    let rect = rect.integral
    return "\(Int(rect.minX)),\(Int(rect.minY)),\(Int(rect.width)),\(Int(rect.height))"
}

func probeOption(_ name: String, in options: [String]) -> String? {
    guard let index = options.firstIndex(of: name), index + 1 < options.count else {
        return nil
    }
    return options[index + 1]
}

// MARK: Variants.

/// One text of a notification of the app, and the event that posts it.
struct ProbeVariant {
    /// The name of the variant in the files of the evidence.
    let slug: String
    let event: Notifier.Event
    let text: NotificationText
}

func probePackage(_ id: String, _ installed: String?, _ latest: String) -> OutdatedPackage {
    OutdatedPackage(id: id, name: nil, installedVersion: installed, latestVersion: latest)
}

/// The report that `mpm --table-format json upgrade` prints, as `NotificationTextTests` writes it.
func probeReport(_ rows: [(manager: String, id: String, from: String, to: String, status: String)]) -> ChangeReport? {
    var managers: [String: [[String: Any]]] = [:]
    for row in rows {
        managers[row.manager, default: []].append([
            "id": row.id, "name": NSNull(), "from_version": row.from, "to_version": row.to, "status": row.status,
        ])
    }
    let payload = managers.mapValues { packages -> [String: Any] in
        ["packages": packages, "errors": [String]()]
    }
    guard let data = try? JSONSerialization.data(withJSONObject: payload) else {
        return nil
    }
    return ChangeReport.decode(data)
}

/// The texts of the tests of `NotificationTextTests` that build one, in their order, with the packages named
/// after fruits. The managers keep the IDs of real managers, since the app names no other.
func probeVariants() -> [ProbeVariant] {
    let fruits = ["apricot", "fig", "kiwi", "lime", "mango"]
    func manager(_ id: String, _ packages: [OutdatedPackage], errors: [String] = []) -> ManagerOutdated {
        ManagerOutdated(id: id, name: id, packages: packages, errors: errors)
    }
    // What the store reports when the process of an upgrade exits with an error.
    let failure = ProcessRunnerError.exited(code: 1).errorDescription ?? "Process exited with code 1."
    let entries: [(String, Notifier.Event, NotificationText?)] = [
        (
            "new-outdated-one", .newOutdated,
            .newOutdated([manager("brew", [probePackage("mango", "1.4.2", "1.5.0")])])
        ),
        (
            "new-outdated-no-installed-version", .newOutdated,
            .newOutdated([manager("brew", [probePackage("mango", nil, "1.5.0")])])
        ),
        (
            "new-outdated-several", .newOutdated,
            .newOutdated([manager("brew", fruits.map { probePackage($0, "1.0", "2.0") })])
        ),
        (
            "new-outdated-three", .newOutdated,
            .newOutdated([manager("brew", ["apricot", "fig", "mango"].map { probePackage($0, "1.0", "2.0") })])
        ),
        (
            "failed-check-cause", .failedCheck,
            .failedCheck(
                CommandFailure(
                    MPMServiceError.commandFailed(
                        arguments: ["outdated"], exitCode: 2,
                        stderr: "Usage: mpm [OPTIONS] COMMAND [ARGS]...\n\nError: No such option: --basket."
                    )))
        ),
        ("failed-check-no-output", .failedCheck, .failedCheck(CommandFailure(MPMServiceError.emptyOutput))),
        (
            "failed-manager-one", .failedCheck,
            .failedManagers([manager("brew", []), manager("npm", [], errors: ["timeout", "no network"])])
        ),
        (
            "failed-managers-several", .failedCheck,
            .failedManagers([manager("npm", [], errors: ["timeout"]), manager("pip", [], errors: ["no network"])])
        ),
        (
            "upgrade-one-package", .finishedUpgrade,
            .finishedUpgrade(
                title: "Upgrade mango", succeeded: true, detail: nil,
                report: probeReport([("brew", "mango", "1.4.2", "1.5.0", "upgraded")])
            )
        ),
        (
            "upgrade-outcomes", .finishedUpgrade,
            .finishedUpgrade(
                title: "Upgrade everything", succeeded: true, detail: nil,
                report: probeReport([
                    ("brew", "apricot", "1.0", "1.1", "upgraded"),
                    ("brew", "fig", "2.3", "2.4", "upgraded"),
                    ("brew", "lime", "3.1", "3.2", "cooldown"),
                    ("npm", "kiwi", "0.9", "1.0", "upgraded"),
                    ("npm", "mango", "1.4.2", "1.5.0", "still outdated"),
                ])
            )
        ),
        (
            "upgrade-no-change", .finishedUpgrade,
            .finishedUpgrade(title: "Upgrade all npm packages", succeeded: true, detail: nil, report: probeReport([]))
        ),
        (
            "upgrade-no-change-error", .finishedUpgrade,
            .finishedUpgrade(
                title: "Upgrade everything", succeeded: true, detail: nil,
                report: ChangeReport.decode(
                    Data(#"{"npm": {"packages": [], "errors": ["timeout", "no network"]}}"#.utf8))
            )
        ),
        (
            "upgrade-no-report", .finishedUpgrade,
            .finishedUpgrade(title: "Upgrade everything", succeeded: true, detail: nil, report: nil)
        ),
        (
            "upgrade-failed", .finishedUpgrade,
            .finishedUpgrade(title: "Upgrade mango", succeeded: false, detail: failure, report: nil)
        ),
        ("app-update", .appUpdate, .appUpdate(version: "0.5.0")),
    ]
    return entries.compactMap { slug, event, text in
        guard let text else {
            say("variant slug=\(slug) error=no-text")
            return nil
        }
        return ProbeVariant(slug: slug, event: event, text: text)
    }
}

func probeNumber(_ index: Int) -> String {
    String(format: "%02d", index)
}

func probePrintVariants() -> Int32 {
    let variants = probeVariants()
    for (offset, variant) in variants.enumerated() {
        say(
            "variant \(probeNumber(offset + 1)) slug=\(variant.slug) event=\(variant.event.rawValue)"
                + " title=\(variant.text.title) body=\(variant.text.body)"
        )
    }
    say("variants count=\(variants.count)")
    return 0
}

// MARK: Windows and displays.

/// A window on screen, as the window server lists it. Its name needs the Screen Recording grant, and the probe
/// reads no name.
struct ProbeWindow {
    let number: Int
    let owner: String
    let pid: Int32
    let layer: Int
    let bounds: CGRect
    let alpha: Double
}

func probeWindows() -> [ProbeWindow] {
    let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
    guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
        return []
    }
    return list.compactMap { info in
        guard let number = info[kCGWindowNumber as String] as? Int,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else {
            return nil
        }
        return ProbeWindow(
            number: number,
            owner: info[kCGWindowOwnerName as String] as? String ?? "unknown",
            pid: Int32(info[kCGWindowOwnerPID as String] as? Int ?? -1),
            layer: info[kCGWindowLayer as String] as? Int ?? 0,
            bounds: rect,
            alpha: info[kCGWindowAlpha as String] as? Double ?? 1
        )
    }
}

/// The owner of the indicator that macOS puts in the menu bar while a program records the screen. It
/// comes with each `screencapture`, and no notification is drawn by it.
let probeIndicatorOwner = "Window Server"

/// The owner keeps no space, so that each pair of the line splits on spaces.
func probeDescribe(_ window: ProbeWindow) -> String {
    "number=\(window.number) owner=\(window.owner.replacingOccurrences(of: " ", with: "_")) pid=\(window.pid)"
        + " layer=\(window.layer) bounds=\(probeRect(window.bounds)) alpha=\(window.alpha)"
}

func probeListWindows() -> Int32 {
    var ids = [CGDirectDisplayID](repeating: 0, count: 16)
    var count: UInt32 = 0
    CGGetActiveDisplayList(UInt32(ids.count), &ids, &count)
    for id in ids.prefix(Int(count)) {
        say(
            "display id=\(id) main=\(id == CGMainDisplayID()) bounds=\(probeRect(CGDisplayBounds(id)))"
                + " pixels=\(CGDisplayPixelsWide(id))x\(CGDisplayPixelsHigh(id))"
                + " mirrors=\(CGDisplayMirrorsDisplay(id)) in-mirror-set=\(CGDisplayIsInMirrorSet(id) != 0)"
        )
    }
    for window in probeWindows() {
        say("window \(probeDescribe(window))")
    }
    return 0
}

// MARK: Bundle.

/// What macOS reads of the bundle that the process runs from: the banner takes its icon and its name.
func probeBundle() -> Int32 {
    let bundle = Bundle.main
    let icon = bundle.object(forInfoDictionaryKey: "CFBundleIconFile") as? String ?? ""
    let iconFile = bundle.path(forResource: icon, ofType: "icns") == nil ? "missing" : "present"
    let name = bundle.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "none"
    say(
        "bundle id=\(bundle.bundleIdentifier ?? "none") name=\(name) icon=\(icon) icon-file=\(iconFile)"
            + " path=\(bundle.bundlePath)"
    )
    return 0
}

// MARK: Settings.

func probeName(_ status: UNAuthorizationStatus) -> String {
    switch status {
    case .notDetermined:
        return "notDetermined"
    case .denied:
        return "denied"
    case .authorized:
        return "authorized"
    case .provisional:
        return "provisional"
    @unknown default:
        return "unknown\(status.rawValue)"
    }
}

func probeName(_ setting: UNNotificationSetting) -> String {
    switch setting {
    case .notSupported:
        return "notSupported"
    case .disabled:
        return "disabled"
    case .enabled:
        return "enabled"
    @unknown default:
        return "unknown\(setting.rawValue)"
    }
}

func probeName(_ style: UNAlertStyle) -> String {
    switch style {
    case .none:
        return "none"
    case .banner:
        return "banner"
    case .alert:
        return "alert"
    @unknown default:
        return "unknown\(style.rawValue)"
    }
}

func probeName(_ previews: UNShowPreviewsSetting) -> String {
    switch previews {
    case .always:
        return "always"
    case .whenAuthenticated:
        return "whenAuthenticated"
    case .never:
        return "never"
    @unknown default:
        return "unknown\(previews.rawValue)"
    }
}

/// The error last: its message holds spaces.
func probeName(_ error: Error?) -> String {
    guard let error else {
        return "none"
    }
    let failure = error as NSError
    return "\(failure.domain):\(failure.code) \(failure.localizedDescription)"
}

func probeDescribe(_ settings: UNNotificationSettings) -> String {
    [
        "authorizationStatus=\(probeName(settings.authorizationStatus))",
        "alertSetting=\(probeName(settings.alertSetting))",
        "alertStyle=\(probeName(settings.alertStyle))",
        "soundSetting=\(probeName(settings.soundSetting))",
        "badgeSetting=\(probeName(settings.badgeSetting))",
        "notificationCenterSetting=\(probeName(settings.notificationCenterSetting))",
        "lockScreenSetting=\(probeName(settings.lockScreenSetting))",
        "showPreviewsSetting=\(probeName(settings.showPreviewsSetting))",
        "criticalAlertSetting=\(probeName(settings.criticalAlertSetting))",
        "timeSensitiveSetting=\(probeName(settings.timeSensitiveSetting))",
        "scheduledDeliverySetting=\(probeName(settings.scheduledDeliverySetting))",
        "directMessagesSetting=\(probeName(settings.directMessagesSetting))",
        "providesAppNotificationSettings=\(settings.providesAppNotificationSettings)",
    ].joined(separator: " ")
}

/// Prints what `getNotificationSettings` reports for the bundle.
@MainActor
func probePrintSettings(label: String) {
    let box = ProbeBox<UNNotificationSettings>()
    UNUserNotificationCenter.current().getNotificationSettings { box.set($0) }
    guard probeTurn(for: 10, until: { box.value != nil }), let settings = box.value else {
        say("settings label=\(label) unavailable")
        return
    }
    say("settings label=\(label) \(probeDescribe(settings))")
}

/// Prints what the app itself reads: the *Notifications* pane of its Settings warns when `isDenied` holds.
@MainActor
func probePrintNotifier(_ notifier: Notifier) {
    let done = ProbeBox<Bool>()
    Task { @MainActor in
        await notifier.refreshAuthorization()
        done.set(true)
    }
    let answered = probeTurn(for: 10) { done.value != nil }
    say("notifier available=\(notifier.isAvailable) answered=\(answered) isDenied=\(notifier.isDenied)")
}

// MARK: Subcommands that reach Notification Center.

@MainActor
func probeSettings(_ notifier: Notifier, label: String) -> Int32 {
    probePrintSettings(label: label)
    probePrintNotifier(notifier)
    return 0
}

/// Asks for the right to post, with the options of `Notifier.requestAuthorization`, and waits `timeout` seconds
/// at most for the answer: the driver can answer the prompt of macOS meanwhile, or leave it.
@MainActor
func probeRequest(_ notifier: Notifier, timeout: TimeInterval) -> Int32 {
    probePrintSettings(label: "before")
    let box = ProbeBox<String>()
    let start = Date()
    UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, error in
        box.set("granted=\(granted) after=\(probeSeconds(since: start)) error=\(probeName(error))")
    }
    if probeTurn(for: timeout, until: { box.value != nil }), let answer = box.value {
        say("request \(answer)")
    } else {
        say("request unanswered after=\(probeSeconds(since: start))")
    }
    probePrintSettings(label: "after")
    probePrintNotifier(notifier)
    return 0
}

/// Posts `variant` through the notifier of the app, or nothing when `variant` is `nil`, then watches the
/// windows that come on screen.
///
/// The first window that comes, or that moves, writes its rectangle to `ready`. The watch then lasts until
/// `captured` exists, or for `hold` seconds. A posted notification is then removed, and the watch waits for its
/// windows to leave the screen.
@MainActor
func probePost(
    _ notifier: Notifier, variant: ProbeVariant?, index: Int, ready: String?, captured: String?, hold: TimeInterval
) -> Int32 {
    probePrintSettings(label: "post")
    let own = getpid()
    let before = Dictionary(probeWindows().map { ($0.number, $0) }, uniquingKeysWith: { first, _ in first })
    let start = Date()
    if let variant {
        // The switch of the event, in the registration domain: nothing persists.
        UserDefaults.standard.register(defaults: [variant.event.prefKey: true])
        let asked = notifier.post(variant.event, variant.text)
        say(
            "post asked=\(asked) variant=\(probeNumber(index)) slug=\(variant.slug) event=\(variant.event.rawValue)"
                + " title=\(variant.text.title) body=\(variant.text.body)"
        )
    } else {
        say("watch none hold=\(Int(hold))")
    }
    var reported = Set<Int>()
    var arrived = Set<Int>()
    var union: CGRect?
    _ = probeTurn(for: hold) {
        for window in probeWindows()
        where window.pid != own && window.owner != probeIndicatorOwner && !reported.contains(window.number) {
            let kind: String
            if let old = before[window.number] {
                guard old.bounds != window.bounds || old.alpha != window.alpha else {
                    continue
                }
                kind = "changed"
            } else {
                kind = "new"
                arrived.insert(window.number)
            }
            reported.insert(window.number)
            union = union.map { $0.union(window.bounds) } ?? window.bounds
            say("window \(kind) \(probeDescribe(window)) after=\(probeSeconds(since: start))")
        }
        if let union, let ready, !FileManager.default.fileExists(atPath: ready) {
            let rect = probeRect(union)
            try? Data(rect.utf8).write(to: URL(fileURLWithPath: ready), options: .atomic)
            say("ready rect=\(rect) after=\(probeSeconds(since: start))")
        }
        guard let captured else {
            return false
        }
        return FileManager.default.fileExists(atPath: captured)
    }
    say("watch end new-windows=\(reported.count) after=\(probeSeconds(since: start))")
    guard variant != nil else {
        return 0
    }
    let center = UNUserNotificationCenter.current()
    let delivered = ProbeBox<[UNNotification]>()
    center.getDeliveredNotifications { delivered.set($0) }
    _ = probeTurn(for: 5) { delivered.value != nil }
    let identifiers = (delivered.value ?? []).map(\.request.identifier)
    say("delivered count=\(identifiers.count) identifiers=\(identifiers.joined(separator: ","))")
    center.removeAllDeliveredNotifications()
    let removed = Date()
    let gone = probeTurn(for: 6) {
        let current = Set(probeWindows().map(\.number))
        return arrived.isDisjoint(with: current)
    }
    say("window \(gone ? "gone" : "still-up") after=\(probeSeconds(since: removed))")
    return 0
}

// MARK: Entry point.

let probeUsage = """
    usage: notifications-probe variants | windows | bundle
           notifications-probe settings [--label LABEL]
           notifications-probe request [--timeout SECONDS]
           notifications-probe post INDEX|none [--ready FILE] [--captured FILE] [--hold SECONDS]
    """

@MainActor
func probeMain(_ arguments: [String]) -> Int32 {
    guard arguments.count >= 2 else {
        say(probeUsage)
        return 2
    }
    let command = arguments[1]
    let options = Array(arguments.dropFirst(2))
    switch command {
    case "variants":
        return probePrintVariants()
    case "windows":
        return probeListWindows()
    case "bundle":
        return probeBundle()
    case "settings", "request", "post":
        break
    default:
        say(probeUsage)
        return 2
    }
    guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else {
        say("refused: \(command) reaches Notification Center, which only a hosted runner may receive")
        return 3
    }
    // An accessory of the window server, like mpm.app.
    NSApplication.shared.setActivationPolicy(.accessory)
    NSApplication.shared.finishLaunching()
    // A run loop with no source returns at once, and the waits would spin: the timer is a source.
    RunLoop.main.add(Timer(timeInterval: 3600, repeats: true) { _ in }, forMode: .default)
    // The app makes its notifier at launch, which sets the delegate of the center.
    let notifier = Notifier()
    switch command {
    case "settings":
        return probeSettings(notifier, label: probeOption("--label", in: options) ?? "now")
    case "request":
        return probeRequest(notifier, timeout: TimeInterval(probeOption("--timeout", in: options) ?? "") ?? 30)
    default:
        let variants = probeVariants()
        let target = options.first ?? ""
        var variant: ProbeVariant?
        var index = 0
        if target != "none" {
            guard let number = Int(target), variants.indices.contains(number - 1) else {
                say("post error=no-variant-\(target) count=\(variants.count)")
                return 2
            }
            variant = variants[number - 1]
            index = number
        }
        return probePost(
            notifier,
            variant: variant,
            index: index,
            ready: probeOption("--ready", in: options),
            captured: probeOption("--captured", in: options),
            hold: TimeInterval(probeOption("--hold", in: options) ?? "") ?? 10
        )
    }
}

exit(MainActor.assumeIsolated { probeMain(CommandLine.arguments) })
