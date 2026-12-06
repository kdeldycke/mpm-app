import MPMKit
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    @Environment(AppStore.self) private var store
    @AppStorage(PrefKey.refreshIntervalHours) private var refreshIntervalHours = 7.0
    @AppStorage(PrefKey.groupByManager) private var groupByManager = false
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true
    @AppStorage(PrefKey.selectedManagers) private var selectedManagers = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var inventory: [ManagerInfo] = []

    var body: some View {
        Form {
            Section("Refresh") {
                Stepper(value: $refreshIntervalHours, in: 1...48, step: 1) {
                    Text("Check every \(Int(refreshIntervalHours)) hours")
                }
            }
            Section("Layout") {
                Toggle("Group packages by manager", isOn: $groupByManager)
                Toggle("Align versions in a table", isOn: $tableRendering)
            }
            Section("System") {
                Toggle("Launch at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) {
                        applyLaunchAtLogin()
                    }
            }
            Section("Managers") {
                if inventory.isEmpty {
                    Text("Loading manager inventory…")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(inventory) { manager in
                        Toggle(isOn: managerBinding(manager.id)) {
                            HStack {
                                Text(manager.name)
                                Spacer()
                                Text(manager.available ? (manager.version ?? "") : "not found")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(!manager.available)
                    }
                    Text("No selection means every available manager.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Section("Diagnostics") {
                LabeledContent("mpm version", value: store.mpmVersion ?? "unknown")
                LabeledContent("mpm binary", value: store.binaryPath ?? "not found")
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 560)
        .task {
            inventory = await store.loadManagersInventory()
        }
    }

    // MARK: Manager selection.

    /// Empty stored selection means "all available managers".
    private var availableIDs: [String] {
        inventory.filter(\.available).map(\.id)
    }

    private var selectedSet: Set<String> {
        Set(
            selectedManagers.split(separator: ",")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
        )
    }

    private func managerBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: {
                selectedSet.isEmpty ? true : selectedSet.contains(id)
            },
            set: { isOn in
                var selection = selectedSet.isEmpty ? Set(availableIDs) : selectedSet
                if isOn {
                    selection.insert(id)
                } else {
                    selection.remove(id)
                }
                selectedManagers = selection == Set(availableIDs)
                    ? ""
                    : selection.sorted().joined(separator: ",")
            }
        )
    }

    // MARK: Launch at login.

    private func applyLaunchAtLogin() {
        do {
            if launchAtLogin {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            // Registration fails for unbundled `swift run` builds; reflect
            // the real state instead of lying.
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
