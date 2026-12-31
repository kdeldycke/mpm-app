import AppKit
import Foundation
import MPMKit
import Observation

/// App-wide state: the outdated snapshot, refresh scheduling, and upgrade
/// jobs. Stale-while-revalidate: the last snapshot stays on screen during
/// refreshes, and is persisted so the menubar is populated right at launch.
@MainActor
@Observable
final class AppStore {
    private(set) var snapshot: OutdatedSnapshot?
    /// The check that runs, and the check that waits for its end.
    private var checks = CheckQueue()
    private(set) var lastRefreshError: CommandFailure?
    /// Why the last upgrade opened no terminal, until the next upgrade or check.
    private(set) var terminalError: CommandFailure?
    private(set) var managersInventory: [ManagerInfo] = []
    /// Why mpm did not answer the last request for that list.
    private(set) var managersInventoryError: CommandFailure?
    private(set) var activeJob: UpgradeJob?
    /// The version of mpm, once it answered: see `loadVersion()`.
    private(set) var mpmVersion: String?
    /// The configuration file mpm reads, once probed.
    private(set) var mpmConfiguration: MPMConfiguration?
    /// When the next automatic check runs.
    private(set) var nextCheck: Date?
    let binaryPath: String?
    /// Posts the notifications that the Settings turn on.
    let notifier: Notifier

    @ObservationIgnored private let service: MPMService?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var timer: Timer?
    /// Start of the last check, successful or not.
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var consumeTask: Task<Void, Never>?
    /// The check that runs, which `cancelRefresh()` stops.
    @ObservationIgnored private var refreshTask: Task<OutdatedSnapshot, Error>?
    /// The upgrades that run in a terminal, by the marker file that their
    /// script deletes when mpm exits.
    private(set) var terminalJobs: [URL: UpgradeTarget] = [:]
    @ObservationIgnored private var terminalPoll: Timer?
    /// Opens the script of an upgrade in the terminal app, and tells whether it
    /// did. `tools/panel_snapshot.swift` replaces it, to draw the panel when no
    /// terminal opens.
    @ObservationIgnored var openScript: @MainActor (URL) -> Bool = { NSWorkspace.shared.open($0) }
    @ObservationIgnored private var observerTokens: [Any] = []

    init() {
        let binary = MPMBinary.locate()
        binaryPath = binary?.path
        service = binary.map { MPMService(binary: $0) }
        notifier = Notifier()
        snapshot = Self.loadCachedSnapshot()
        convertManagerExceptions()
        scheduleNextCheck()
        observeWake()
        observeDefaultsChanges()
        Task {
            await loadVersion()
            await loadConfiguration()
            await refreshIfStale()
        }
    }

    /// Probes the configuration file of mpm again: the Settings call it when
    /// they open, since a file can appear or move at any time.
    func loadConfiguration() async {
        guard let service else {
            return
        }
        mpmConfiguration = try? await service.configuration()
    }

    /// Asks mpm for its version, until it answers once: at launch, then each time
    /// the Settings open.
    func loadVersion() async {
        guard let service, mpmVersion == nil else {
            return
        }
        // A call that fails leaves the answer of another one that ran beside it.
        if let version = try? await service.version() {
            mpmVersion = version
        }
    }

    // MARK: Refresh.

    /// Whether a check runs.
    var isRefreshing: Bool {
        checks.isRunning
    }

    /// Checks for outdated packages, unless a check runs: that check answers
    /// the request.
    func refresh() async {
        guard let service, checks.request() else {
            return
        }
        await runChecks(with: service, syncFirst: true)
    }

    /// Checks again once an upgrade ended, without the redundant sync. A check
    /// that runs started before the end of the upgrade, so another check
    /// follows it: see `CheckQueue`.
    private func refreshAfterUpgrade() async {
        guard let service, checks.requestAfterUpgrade() else {
            return
        }
        await runChecks(with: service, syncFirst: false)
    }

    /// Runs the check that `checks` started, then the check that waits for its
    /// end, if any.
    private func runChecks(with service: MPMService, syncFirst: Bool) async {
        var syncFirst = syncFirst
        repeat {
            await runCheck(with: service, syncFirst: syncFirst)
            // The check that waits follows an upgrade: the sync is redundant.
            syncFirst = false
        } while checks.finish()
    }

    private func runCheck(with service: MPMService, syncFirst: Bool) async {
        lastAttempt = Date()
        terminalError = nil
        let previousError = lastRefreshError
        let selection = managerRules().selection
        guard !selection.coversNothing else {
            report(CommandFailure(reason: Self.noManagerMessage), after: previousError)
            scheduleNextCheck()
            return
        }
        // A failed check keeps the snapshot of the last check that worked.
        let previous = snapshot
        lastRefreshError = nil
        let task = Task {
            try await service.outdated(selection: selection, syncFirst: syncFirst)
        }
        refreshTask = task
        do {
            let fresh = try await task.value
            snapshot = fresh
            persistSnapshot(fresh)
            notifier.post(.newOutdated, NotificationText.newOutdated(fresh.newPackages(since: previous)))
            notifier.post(.failedCheck, NotificationText.failedManagers(fresh.newlyFailingManagers(since: previous)))
        } catch is CancellationError {
            // A stopped check changes nothing: the panel keeps what it showed.
            lastRefreshError = previousError
        } catch {
            report(Self.failure(error), after: previousError)
        }
        refreshTask = nil
        scheduleNextCheck()
    }

    /// Shows why a check failed, and notifies it when the check before it did
    /// not fail with the same error.
    private func report(_ failure: CommandFailure, after previousError: CommandFailure?) {
        lastRefreshError = failure
        if failure != previousError {
            notifier.post(.failedCheck, NotificationText.failedCheck(failure))
        }
    }

    /// Stops the check that runs. The next check comes one period after the
    /// start of the stopped one, or at once when an upgrade ended during it.
    func cancelRefresh() {
        refreshTask?.cancel()
    }

    func refreshIfStale() async {
        guard let generatedAt = snapshot?.generatedAt else {
            await refresh()
            return
        }
        if Date().timeIntervalSince(generatedAt) > refreshInterval() {
            await refresh()
        }
    }

    /// Re-dates the snapshot without a new check, for a draw with a stable footer.
    ///
    /// The footer formats how long ago the last check ran, and a decode stamps
    /// that date when it runs: a draw that waits for layout reads `now` in one
    /// run and `1 second ago` in the next. `tools/panel_snapshot.swift` calls
    /// this to land the reading in a minute that does not move. Nothing is
    /// persisted, so the cache keeps the date of the real check.
    func pinSnapshotDate(_ date: Date) {
        guard let snapshot else {
            return
        }
        self.snapshot = OutdatedSnapshot(
            generatedAt: date,
            managers: snapshot.managers
        )
    }

    // MARK: Upgrades.

    // Each upgrade runs where `inTerminal` says, or where
    // `upgradesInTerminal` says when it is nil: the context menu of an upgrade
    // names the place, and a click leaves it to the Settings and the Option key.

    func upgradePackage(_ package: OutdatedPackage, manager: ManagerOutdated, inTerminal: Bool? = nil) {
        launchUpgrade(
            title: "Upgrade \(package.displayName)",
            arguments: MPMService.upgradeOneArguments(managerID: manager.id, packageID: package.id),
            target: .package(managerID: manager.id, packageID: package.id),
            inTerminal: inTerminal
        )
    }

    func upgradeAll(manager: ManagerOutdated, inTerminal: Bool? = nil) {
        launchUpgrade(
            title: "Upgrade all \(manager.id) packages",
            arguments: MPMService.upgradeManagerArguments(managerID: manager.id),
            target: .manager(manager.id),
            inTerminal: inTerminal
        )
    }

    func upgradeEverything(inTerminal: Bool? = nil) {
        guard let selection = everythingSelection() else {
            return
        }
        launchUpgrade(
            title: "Upgrade everything",
            arguments: MPMService.upgradeEverythingArguments(selection: selection),
            target: .everything,
            inTerminal: inTerminal
        )
    }

    /// Whether an upgrade runs in the panel, which runs one at a time.
    var isJobRunning: Bool {
        activeJob?.isRunning == true
    }

    /// Whether the upgrade of this target runs right now, in the panel or in a
    /// terminal.
    func isUpgrading(_ target: UpgradeTarget) -> Bool {
        canStop(target) || terminalJobs.values.contains(target)
    }

    /// Whether `cancelActiveJob()` stops the upgrade of this target: it then
    /// runs in the panel. The app cannot stop an upgrade in a terminal.
    func canStop(_ target: UpgradeTarget) -> Bool {
        isJobRunning && activeJob?.target == target
    }

    /// Whether any upgrade runs right now, in the panel or in a terminal.
    var isUpgradingAnything: Bool {
        isJobRunning || !terminalJobs.isEmpty
    }

    /// The command line of an upgrade, as the panel shows it.
    func commandLine(_ arguments: [String]) -> String {
        MPMService.displayCommand(cooldownFlags() + arguments)
    }

    /// The command line of "Upgrade everything", with the managers of the
    /// Settings, or `nil` when they block every manager: nothing runs then.
    var upgradeEverythingCommandLine: String? {
        everythingSelection().map { commandLine(MPMService.upgradeEverythingArguments(selection: $0)) }
    }

    /// `--cooldown` with the policy of the Settings, when the binary accepts
    /// its keywords.
    private func cooldownFlags() -> [String] {
        guard MPMService.supportsCooldownKeywords(version: mpmVersion) else {
            return []
        }
        let stored = settings.string(forKey: PrefKey.cooldownPolicy) ?? ""
        return (CooldownPolicy(rawValue: stored) ?? .appDefault).flags
    }

    /// Whether an upgrade runs in a terminal rather than in the console of the
    /// panel. The Settings choose the default, and holding Option while
    /// clicking picks the other one, like the alternate items of the SwiftBar
    /// plugin.
    var upgradesInTerminal: Bool {
        defaults.bool(forKey: PrefKey.upgradeInTerminal) != NSEvent.modifierFlags.contains(.option)
    }

    private func launchUpgrade(title: String, arguments: [String], target: UpgradeTarget, inTerminal: Bool?) {
        let arguments = cooldownFlags() + arguments
        terminalError = nil
        if inTerminal ?? upgradesInTerminal {
            openInTerminal(arguments: arguments, target: target)
        } else {
            startJob(title: title, arguments: arguments, target: target)
        }
    }

    /// The bug report form of mpm, which the terminal of an upgrade points to,
    /// in gray, once mpm exits. mpm prints its own pre-filled link only for a
    /// problem it detects, like a version it cannot read.
    private static let bugReportURL =
        "https://github.com/kdeldycke/meta-package-manager/issues/new?template=bug-report.yml"

    /// Runs an upgrade in a new window of a terminal, through a `.command`
    /// file that the terminal opens. No Automation permission is needed, unlike
    /// a script that drives Terminal.app. The file deletes itself and its
    /// folder when it starts.
    ///
    /// A marker file stands for the running upgrade: the app creates it, and
    /// the script deletes it once mpm exits, or when its window closes. The
    /// app polls it to show the upgrade as running, then checks again for
    /// outdated packages.
    ///
    /// mpm draws its output in the `dark` palette of click-extra unless told
    /// otherwise, and some of its colors are lost on a light window. The
    /// script asks for the `auto` palette, which follows `CLITHEME`: the
    /// appearance of the Mac, that the Basic profile of Terminal.app follows too.
    /// A value that the user exports wins, and so does a theme in the
    /// configuration of mpm.
    private func openInTerminal(arguments: [String], target: UpgradeTarget) {
        guard let binaryPath else {
            return
        }
        // A terminal shows the colors that the panel's console drops.
        let visible = arguments.filter { $0 != "--no-color" }
        let shellEnv = MPMService.supportsShellEnv(version: mpmVersion) ? ["--shell-env"] : []
        let command = ([binaryPath] + shellEnv + visible).map(Self.shellQuoted).joined(separator: " ")
        let id = UUID().uuidString
        let marker = FileManager.default.temporaryDirectory.appendingPathComponent("mpm-upgrade-\(id).running")
        let removeMarker = "rm -f -- \(Self.shellQuoted(marker.path))"
        let appearance = NSApp.effectiveAppearance.isDark ? "dark" : "light"
        // Terminal.app prints its login banner, a prompt and the path of the
        // script before the script runs: `clear` starts the window on the
        // command of the upgrade. The script waits for a key before it ends: a
        // profile of Terminal.app set to close the window when the shell exits
        // cleanly would otherwise take the output away as soon as mpm
        // succeeds. After the key, the script exits with status 0 whatever mpm
        // returned, which the exit line shows: such a profile then also closes
        // the window of a failed upgrade, as the last line says.
        let script = """
            #!/bin/zsh
            rm -f -- "$0"
            rmdir -- "${0:h}" 2>/dev/null
            clear
            trap \(Self.shellQuoted(removeMarker)) EXIT HUP INT TERM
            export CLICK_EXTRA_THEME="${CLICK_EXTRA_THEME:-auto}" CLITHEME="${CLITHEME:-\(appearance)}"
            print -r -- \(Self.shellQuoted(ShellPrompt.line(MPMService.displayCommand(arguments))))
            \(command)
            exit_code=$?
            \(removeMarker)
            print
            # The glyphs and colors of the outcome that mpm prints for each of its
            # operations: the `OK_GLYPH` and `KO_GLYPH` of click-extra, in the
            # green and red of the `success` and `error` slots of its palettes.
            # Keep them in step, so this line reads like the output of mpm.
            if (( exit_code == 0 )); then
              print -P -- "%F{green}✓%f mpm exited with code 0."
            else
              print -P -- "%F{red}✘%f mpm exited with code $exit_code."
            fi
            print -P -- '%F{8}If the output looks wrong, copy it into a bug report: \(Self.bugReportURL)%f'
            print
            print -P -- '%B⏎ Press any key to close this window.%b'
            read -sk1
            exit 0

            """
        // Terminal.app shows the name of the script in its title: a folder of
        // its own keeps that name the same for each upgrade.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("mpm-upgrade-\(id)")
        let url = folder.appendingPathComponent("mpm-upgrade.command")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            FileManager.default.createFile(atPath: marker.path, contents: nil)
            guard openScript(url) else {
                throw TerminalError.scriptNotOpened
            }
            trackTerminalJob(marker: marker, target: target)
        } catch {
            // The script deletes these files, and it never ran.
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: marker)
            terminalError = CommandFailure(
                command: MPMService.displayCommand(arguments),
                reason: error.localizedDescription
            )
        }
    }

    private func trackTerminalJob(marker: URL, target: UpgradeTarget) {
        terminalJobs[marker] = target
        guard terminalPoll == nil else {
            return
        }
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollTerminalJobs()
            }
        }
        // .common mode: keep firing while menus and panels are open.
        RunLoop.main.add(timer, forMode: .common)
        terminalPoll = timer
    }

    /// Forgets the upgrades in a terminal whose marker is gone, then checks
    /// again for outdated packages, without the redundant sync.
    private func pollTerminalJobs() {
        let finished = terminalJobs.keys.filter { !FileManager.default.fileExists(atPath: $0.path) }
        guard !finished.isEmpty else {
            return
        }
        for marker in finished {
            terminalJobs[marker] = nil
        }
        if terminalJobs.isEmpty {
            terminalPoll?.invalidate()
            terminalPoll = nil
        }
        Task {
            await refreshAfterUpgrade()
        }
    }

    /// One shell word in single quotes, a single quote inside closing and
    /// reopening them.
    private static func shellQuoted(_ word: String) -> String {
        "'" + word.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Stops the console of the upgrade that runs in the panel, while mpm
    /// completes it: see `MPMService.upgradeStream(arguments:)`.
    func cancelActiveJob() {
        consumeTask?.cancel()
    }

    func dismissJob() {
        if activeJob?.isRunning == false {
            activeJob = nil
        }
    }

    private func startJob(title: String, arguments: [String], target: UpgradeTarget) {
        guard let service, !isJobRunning else {
            return
        }
        let job = UpgradeJob(title: title, command: MPMService.displayCommand(arguments), target: target)
        activeJob = job
        // The report of what moved comes as JSON, for the console to render.
        // The displayed command leaves the flag out: it changes no outcome.
        let reported = ["--table-format", "json"] + arguments
        consumeTask = Task { [weak self] in
            do {
                for try await line in service.upgradeStream(arguments: reported) {
                    job.append(line)
                }
                // The stream of a stopped upgrade ends without an error.
                try Task.checkCancellation()
                job.finish(success: true, detail: nil)
            } catch is CancellationError {
                job.finish(success: false, detail: "Stopped.")
            } catch {
                job.finish(success: false, detail: Self.failure(error).reason)
            }
            // The user who cancels an upgrade needs no notification of it.
            if !Task.isCancelled {
                self?.notifier.post(
                    .finishedUpgrade,
                    NotificationText.finishedUpgrade(
                        title: job.title, succeeded: job.succeeded, detail: job.detail, report: job.report
                    )
                )
            }
            // Versions changed: re-check, without the redundant sync.
            await self?.refreshAfterUpgrade()
        }
    }

    // MARK: Managers inventory.

    /// Asks mpm for the managers it supports, and which of them the Mac has.
    /// The Settings ask at each opening, since a manager can come or go while
    /// the app runs. The list of the last answer stays until the next answer,
    /// and when mpm fails.
    func loadManagersInventory() async {
        managersInventoryError = nil
        guard let service else {
            managersInventoryError = CommandFailure(reason: Self.noBinaryMessage)
            return
        }
        do {
            managersInventory = try await service.managers()
        } catch {
            // Settings that close before the answer stop mpm: that is no error.
            guard !Task.isCancelled else {
                return
            }
            managersInventoryError = Self.failure(error)
        }
    }

    // MARK: Preferences plumbing.

    /// The user defaults, for a setting that a view shows, like the managers
    /// in a command line. SwiftUI draws the view again once a setting changes.
    /// A view that reads `defaults` keeps its old text, also when the panel
    /// opens again.
    private var settings: UserDefaults {
        access(keyPath: \.settings)
        return defaults
    }

    private func managerPolicy() -> ManagerPolicy {
        settings.string(forKey: PrefKey.managerPolicy).flatMap(ManagerPolicy.init) ?? .appDefault
    }

    /// The rules of the Settings on the managers.
    private func managerRules() -> ManagerRules {
        ManagerRules(
            policy: managerPolicy(),
            accepted: settings.string(forKey: PrefKey.managersAccepted) ?? "",
            blocked: settings.string(forKey: PrefKey.managersBlocked) ?? ""
        )
    }

    /// The managers of "Upgrade everything", or `nil` when the Settings block
    /// each one that mpm found, for their list or for the last check. A check
    /// still asks mpm then, which can find a new manager.
    private func everythingSelection() -> ManagerSelection? {
        let rules = managerRules()
        let listed = managersInventory.filter(\.available).map(\.id)
        let checked = snapshot?.managers.map(\.id) ?? []
        return rules.blockEveryManager(of: Set(listed + checked)) ? nil : rules.selection
    }

    /// Gives the managers of a user of `0.4.0` their rules, at the first launch
    /// of a later version. The old key stays, for a user who goes back.
    private func convertManagerExceptions() {
        guard defaults.object(forKey: PrefKey.managersAccepted) == nil,
            defaults.object(forKey: PrefKey.managersBlocked) == nil,
            let exceptions = defaults.string(forKey: PrefKey.managerExceptions)
        else {
            return
        }
        let rules = ManagerRules(policy: managerPolicy(), exceptions: exceptions)
        defaults.set(ManagerRules.list(of: rules.accepted), forKey: PrefKey.managersAccepted)
        defaults.set(ManagerRules.list(of: rules.blocked), forKey: PrefKey.managersBlocked)
    }

    private func refreshInterval() -> TimeInterval {
        RefreshInterval.hours(stored: defaults.double(forKey: PrefKey.refreshIntervalHours)) * 3600
    }

    /// Arms the one timer of the next automatic check, one interval after the
    /// start of the last check, or after the cached snapshot at launch. The
    /// panel shows the same date, which a check, a change of interval and a
    /// wake from sleep all move.
    private func scheduleNextCheck() {
        let base = lastAttempt ?? snapshot?.generatedAt ?? Date()
        let fireDate = max(base.addingTimeInterval(refreshInterval()), Date())
        if fireDate == nextCheck, timer?.isValid == true {
            return
        }
        timer?.invalidate()
        let newTimer = Timer(fire: fireDate, interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in
                await self?.refresh()
            }
        }
        // .common mode: keep firing while menus and panels are open.
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        nextCheck = fireDate
    }

    private func observeWake() {
        let token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshIfStale()
            }
        }
        observerTokens.append(token)
    }

    private func observeDefaultsChanges() {
        let token = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.withMutation(keyPath: \.settings) {}
                self?.scheduleNextCheck()
            }
        }
        observerTokens.append(token)
    }

    // MARK: Snapshot persistence.

    private static var cacheURL: URL {
        let base =
            FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        // Not `Application Support/mpm`: that is the configuration folder of the
        // mpm CLI, which reads every `*.json` file in it as configuration.
        return base.appendingPathComponent("mpm-app/snapshot.json")
    }

    private static func loadCachedSnapshot() -> OutdatedSnapshot? {
        guard let data = try? Data(contentsOf: cacheURL) else {
            return nil
        }
        return try? JSONDecoder().decode(OutdatedSnapshot.self, from: data)
    }

    private func persistSnapshot(_ snapshot: OutdatedSnapshot) {
        let url = Self.cacheURL
        try? FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if let data = try? JSONEncoder().encode(snapshot) {
            try? data.write(to: url, options: .atomic)
        }
    }

    /// The error of an app without its mpm, like a development build.
    static let noBinaryMessage = "Vendored mpm binary not found."

    /// The error of a check that has no manager to check, and why "Upgrade
    /// everything" is off then.
    static let noManagerMessage = "The Settings block every manager."

    /// What the app shows of an error of mpm. The Settings can lead mpm to no
    /// manager: they say so better than its own error does.
    private static func failure(_ error: Error) -> CommandFailure {
        if let failure = error as? MPMServiceError, failure.isNoManagerSelected {
            return CommandFailure(reason: noManagerMessage)
        }
        return CommandFailure(error)
    }
}

/// Why an upgrade opened no terminal, when macOS gives no error of its own.
private enum TerminalError: LocalizedError {
    case scriptNotOpened

    var errorDescription: String? {
        "macOS opened no app for the .command file of the upgrade."
    }
}

/// What an upgrade job upgrades, so the panel can mark the row that started it.
enum UpgradeTarget: Equatable {
    case package(managerID: String, packageID: String)
    case manager(String)
    case everything
}

/// One streamed upgrade run, displayed by the console section.
@MainActor
@Observable
final class UpgradeJob: Identifiable {
    struct Line: Equatable, Identifiable {
        let id: Int
        let text: String
        let isStderr: Bool
    }

    static let maxLines = 5000

    let id = UUID()
    let title: String
    /// The human-typeable command, shown for transparency.
    let command: String
    let target: UpgradeTarget
    private(set) var lines: [Line] = []
    private(set) var isRunning = true
    private(set) var succeeded = false
    private(set) var detail: String?

    @ObservationIgnored private var counter = 0

    init(title: String, command: String, target: UpgradeTarget) {
        self.title = title
        self.command = command
        self.target = target
    }

    func append(_ line: OutputLine) {
        counter += 1
        lines.append(Line(id: counter, text: line.text, isStderr: line.isStderr))
        if lines.count > Self.maxLines {
            lines.removeFirst(lines.count - Self.maxLines)
        }
    }

    /// What the upgrade changed, once it ended, when mpm reported it as JSON.
    private(set) var report: ChangeReport?

    /// The last line mpm wrote on standard error: where the upgrade stands.
    var progressLine: String? {
        lines.last { $0.isStderr && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }?.text
    }

    func finish(success: Bool, detail: String?) {
        isRunning = false
        succeeded = success
        self.detail = detail
        let output = lines.filter { !$0.isStderr }.map(\.text).joined(separator: "\n")
        report = ChangeReport.decode(Data(output.utf8))
    }

    /// The whole upgrade as one text, for a bug report.
    var transcript: String {
        ShellPrompt.transcript(
            command,
            output: lines.map(\.text).joined(separator: "\n"),
            end: isRunning ? nil : detail ?? MPMService.exitLine(0)
        )
    }
}
