import AppKit
import MPMKit
import SwiftUI

/// The menubar panel: manager sections of outdated packages, upgrade actions,
/// inline console, and footer status.
struct PanelView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(10)
            Divider()
            content
            if let job = store.activeJob {
                Divider()
                ConsoleView(job: job)
            }
            Divider()
            footer
                .padding(10)
        }
        .frame(width: 400)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("mpm")
                .font(.headline)
            Spacer()
            if store.isRefreshing {
                ProgressView()
                    .controlSize(.small)
            } else {
                Button {
                    Task {
                        await store.refresh()
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .help("Check for outdated packages now")
            }
            SettingsLink {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("Settings")
        }
    }

    @ViewBuilder
    private var content: some View {
        if store.binaryPath == nil {
            messageBox(
                "Vendored mpm binary not found.",
                detail: "Run tools/vendor_mpm.py, or point the \(MPMBinary.overrideVariable) environment variable at an mpm binary."
            )
        } else if let snapshot = store.snapshot {
            if snapshot.totalOutdated == 0, snapshot.totalErrors == 0 {
                allCaughtUp(snapshot)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(snapshot.activeManagers) { manager in
                            ManagerSection(manager: manager)
                        }
                    }
                    .padding(10)
                }
                .frame(maxHeight: 440)
            }
        } else if store.isRefreshing {
            VStack(spacing: 8) {
                ProgressView()
                Text("Checking for outdated packages…")
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        } else {
            VStack(spacing: 8) {
                Text("No data yet.")
                    .foregroundStyle(.secondary)
                Button("Check now") {
                    Task {
                        await store.refresh()
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        if let error = store.lastRefreshError {
            messageBox("Refresh failed.", detail: error)
        }
    }

    private func allCaughtUp(_ snapshot: OutdatedSnapshot) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.seal")
                .font(.largeTitle)
                .foregroundStyle(.green)
            Text("You're all caught up.")
                .font(.headline)
            Text("\(snapshot.managers.count) managers checked")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }

    private func messageBox(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: "exclamationmark.triangle")
                .font(.callout.weight(.medium))
            Text(detail)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                if let generatedAt = store.snapshot?.generatedAt {
                    Text("Checked \(generatedAt, format: .relative(presentation: .named))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let version = store.mpmVersion {
                    Text(verbatim: "mpm \(version)")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            Button("Upgrade everything") {
                store.upgradeEverything()
            }
            .disabled(jobRunning || (store.snapshot?.totalOutdated ?? 0) == 0)
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
    }

    private var jobRunning: Bool {
        store.activeJob?.isRunning == true
    }
}

/// One manager's section: header, package rows, optional errors.
struct ManagerSection: View {
    @Environment(AppStore.self) private var store
    @AppStorage(PrefKey.groupByManager) private var groupByManager = false
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true

    let manager: ManagerOutdated

    var body: some View {
        if groupByManager {
            DisclosureGroup {
                rows
            } label: {
                headerRow
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                headerRow
                rows
            }
        }
    }

    private var headerRow: some View {
        HStack {
            // Mirrors the plugin's two header styles.
            Text(headerText)
                .font(tableRendering ? .callout.monospaced() : .callout)
                .foregroundStyle(.secondary)
            if !manager.errors.isEmpty {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .help("\(manager.errors.count) errors")
            }
            Spacer()
            if !manager.packages.isEmpty {
                Button("Upgrade all") {
                    store.upgradeAll(manager: manager)
                }
                .controlSize(.small)
                .disabled(store.activeJob?.isRunning == true)
                .help(MPMService.displayCommand(MPMService.upgradeManagerArguments(managerID: manager.id)))
            }
        }
    }

    private var headerText: String {
        let plural = manager.packages.count > 1 ? "s" : ""
        if tableRendering {
            return "\(manager.id) - \(manager.packages.count) package\(plural)"
        }
        return "\(manager.packages.count) outdated \(manager.name) package\(plural)"
    }

    @ViewBuilder
    private var rows: some View {
        ForEach(manager.packages) { package in
            PackageRow(package: package, manager: manager)
        }
        if !manager.errors.isEmpty {
            DisclosureGroup("\(manager.errors.count) error\(manager.errors.count > 1 ? "s" : "")") {
                Text(manager.errors.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines))
                    .font(.caption.monospaced())
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.caption)
        }
    }
}

struct PackageRow: View {
    @Environment(AppStore.self) private var store
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true

    let package: OutdatedPackage
    let manager: ManagerOutdated

    var body: some View {
        HStack(spacing: 6) {
            Text(package.displayName)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(versionTransition)
                .font(tableRendering ? .caption.monospaced() : .caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Button {
                store.upgradePackage(package, manager: manager)
            } label: {
                Image(systemName: "arrow.up.circle")
            }
            .buttonStyle(.borderless)
            .disabled(store.activeJob?.isRunning == true)
            .help(MPMService.displayCommand(
                MPMService.upgradeOneArguments(managerID: manager.id, packageID: package.id)
            ))
        }
    }

    private var versionTransition: String {
        "\(package.installedVersion ?? "?") → \(package.latestVersion)"
    }
}
