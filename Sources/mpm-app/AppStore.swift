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
    private(set) var isRefreshing = false
    private(set) var lastRefreshError: String?
    private(set) var managersInventory: [ManagerInfo] = []
    private(set) var activeJob: UpgradeJob?
    private(set) var mpmVersion: String?
    let binaryPath: String?

    @ObservationIgnored private let service: MPMService?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var scheduledInterval: TimeInterval = 0
    @ObservationIgnored private var consumeTask: Task<Void, Never>?
    @ObservationIgnored private var observerTokens: [Any] = []

    init() {
        let binary = MPMBinary.locate()
        binaryPath = binary?.path
        service = binary.map { MPMService(binary: $0) }
        snapshot = Self.loadCachedSnapshot()
        scheduleTimer()
        observeWake()
        observeDefaultsChanges()
        Task {
            await loadVersion()
            await refreshIfStale()
        }
    }

    // MARK: Refresh.

    func refresh(syncFirst: Bool = true) async {
        guard let service, !isRefreshing else {
            return
        }
        isRefreshing = true
        lastRefreshError = nil
        defer {
            isRefreshing = false
        }
        do {
            let fresh = try await service.outdated(
                managerIDs: selectedManagerIDs(),
                syncFirst: syncFirst
            )
            snapshot = fresh
            persistSnapshot(fresh)
        } catch {
            lastRefreshError = Self.friendlyMessage(error)
        }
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

    // MARK: Upgrades.

    func upgradePackage(_ package: OutdatedPackage, manager: ManagerOutdated) {
        startJob(
            title: "Upgrade \(package.displayName)",
            arguments: MPMService.upgradeOneArguments(managerID: manager.id, packageID: package.id)
        )
    }

    func upgradeAll(manager: ManagerOutdated) {
        startJob(
            title: "Upgrade all \(manager.id) packages",
            arguments: MPMService.upgradeManagerArguments(managerID: manager.id)
        )
    }

    func upgradeEverything() {
        startJob(
            title: "Upgrade everything",
            arguments: MPMService.upgradeEverythingArguments(managerIDs: selectedManagerIDs())
        )
    }

    func cancelActiveJob() {
        consumeTask?.cancel()
    }

    func dismissJob() {
        if activeJob?.isRunning == false {
            activeJob = nil
        }
    }

    private func startJob(title: String, arguments: [String]) {
        guard let service, activeJob?.isRunning != true else {
            return
        }
        let job = UpgradeJob(title: title, command: MPMService.displayCommand(arguments))
        activeJob = job
        consumeTask = Task { [weak self] in
            do {
                for try await line in service.upgradeStream(arguments: arguments) {
                    job.append(line)
                }
                job.finish(success: true, detail: nil)
            } catch is CancellationError {
                job.finish(success: false, detail: "Cancelled.")
            } catch {
                job.finish(success: false, detail: Self.friendlyMessage(error))
            }
            // Versions changed: re-check, without the redundant sync.
            await self?.refresh(syncFirst: false)
        }
    }

    // MARK: Managers inventory.

    func loadManagersInventory() async -> [ManagerInfo] {
        if !managersInventory.isEmpty {
            return managersInventory
        }
        guard let service else {
            return []
        }
        if let inventory = try? await service.managers() {
            managersInventory = inventory
        }
        return managersInventory
    }

    // MARK: Preferences plumbing.

    private func selectedManagerIDs() -> [String] {
        let raw = defaults.string(forKey: PrefKey.selectedManagers) ?? ""
        return raw.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private func refreshInterval() -> TimeInterval {
        let hours = defaults.double(forKey: PrefKey.refreshIntervalHours)
        // The plugin's 7-hour convention as default.
        return (hours > 0 ? hours : 7) * 3600
    }

    private func scheduleTimer() {
        let interval = refreshInterval()
        if interval == scheduledInterval, timer != nil {
            return
        }
        timer?.invalidate()
        let newTimer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                await self?.refreshIfStale()
            }
        }
        // .common mode: keep firing while menus and panels are open.
        RunLoop.main.add(newTimer, forMode: .common)
        timer = newTimer
        scheduledInterval = interval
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
                self?.scheduleTimer()
            }
        }
        observerTokens.append(token)
    }

    // MARK: mpm probing.

    private func loadVersion() async {
        guard let service else {
            return
        }
        mpmVersion = try? await service.version()
    }

    // MARK: Snapshot persistence.

    private static var cacheURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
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

    private static func friendlyMessage(_ error: Error) -> String {
        if let localized = error as? LocalizedError, let description = localized.errorDescription {
            return description
        }
        return error.localizedDescription
    }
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
    private(set) var lines: [Line] = []
    private(set) var isRunning = true
    private(set) var succeeded = false
    private(set) var detail: String?

    @ObservationIgnored private var counter = 0

    init(title: String, command: String) {
        self.title = title
        self.command = command
    }

    func append(_ line: OutputLine) {
        counter += 1
        lines.append(Line(id: counter, text: line.text, isStderr: line.isStderr))
        if lines.count > Self.maxLines {
            lines.removeFirst(lines.count - Self.maxLines)
        }
    }

    func finish(success: Bool, detail: String?) {
        isRunning = false
        succeeded = success
        self.detail = detail
    }

    var fullText: String {
        lines.map { ($0.isStderr ? "[stderr] " : "") + $0.text }
            .joined(separator: "\n")
    }
}
