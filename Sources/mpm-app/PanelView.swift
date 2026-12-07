import AppKit
import MPMKit
import SwiftUI

/// The menubar panel: manager sections of outdated packages, upgrade actions,
/// inline console, and footer status.
struct PanelView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openSettings) private var openSettings
    @AppStorage(PrefKey.upgradeInTerminal) private var upgradeInTerminal = false

    /// Narrowest the panel gets. The package table widens it to fit.
    static let minimumWidth: CGFloat = 400

    /// Width at which long text wraps, so that it never widens the panel.
    static let wrappingWidth: CGFloat = 380

    /// Tallest the package list gets before it scrolls.
    static let maxListHeight: CGFloat = 560

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(10)
            Divider()
            content
            if let job = store.activeJob {
                Divider()
                ConsoleView(job: job)
                    // Long output lines must not widen the panel.
                    .frame(idealWidth: Self.minimumWidth, maxWidth: .infinity)
            }
            Divider()
            footer
                .padding(10)
        }
        .frame(minWidth: Self.minimumWidth)
        // A panel opens with the keyboard focus on its first control, the
        // refresh button: like a menu, it draws no focus ring.
        .focusEffectDisabled()
        .background(PanelWindowAnchor())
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
            Button {
                SettingsWindow.present(openSettings)
            } label: {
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
                // The MenuBarExtra window gives the panel its minimum height,
                // and a ScrollView has none: without this layout the list
                // collapses to nothing between the header and the footer.
                IdealSizeLayout(minWidth: Self.minimumWidth, maxHeight: Self.maxListHeight) {
                    ScrollView {
                        OutdatedList(snapshot: snapshot)
                            .padding(10)
                    }
                }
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
                .fixedSize(horizontal: false, vertical: true)
                .frame(idealWidth: Self.wrappingWidth, maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
    }

    private var footer: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                // Redrawn every minute, so the relative times stay true while
                // the panel stays open.
                TimelineView(.everyMinute) { _ in
                    VStack(alignment: .leading, spacing: 2) {
                        if let generatedAt = store.snapshot?.generatedAt {
                            Text("Last check \(generatedAt, format: .relative(presentation: .named))")
                        }
                        if store.isRefreshing {
                            Text("Checking now…")
                        } else if let nextCheck = store.nextCheck {
                            Text("Next check \(nextCheck, format: .relative(presentation: .named))")
                        }
                    }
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
            Button {
                store.upgradeEverything()
            } label: {
                HStack(spacing: 6) {
                    if store.isUpgrading(.everything) {
                        UpgradeSpinner()
                    }
                    Text("Upgrade everything")
                }
            }
            .disabled(jobRunning || (store.snapshot?.totalOutdated ?? 0) == 0)
            .help(
                store.upgradeEverythingCommandLine + "\n"
                    + (upgradeInTerminal ? "Option-click runs it in the panel." : "Option-click runs it in Terminal.")
            )
            Button("Quit") {
                NSApp.terminate(nil)
            }
        }
    }

    private var jobRunning: Bool {
        store.activeJob?.isRunning == true
    }
}

/// The outdated packages of every manager, laid out like mpm's bar plugin
/// renders them in SwiftBar: one section per manager with a count badge, the
/// packages, an "Upgrade all" row, then the manager's errors in red.
///
/// In table mode, the rows are monospace lines padded like the plugin's
/// aligned table, with one set of column widths across all the sections shown,
/// so the arrows of every manager line up on one vertical line. Each row is a
/// menu-like button that highlights under the pointer and upgrades its package.
/// Grouping by manager folds each section into an accordion.
struct OutdatedList: View {
    @Environment(AppStore.self) private var store
    @AppStorage(PrefKey.expandedManagers) private var expandedManagers = ""
    @AppStorage(PrefKey.groupByManager) private var groupByManager = false
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true
    @AppStorage(PrefKey.upgradeInTerminal) private var upgradeInTerminal = false

    let snapshot: OutdatedSnapshot

    /// Horizontal inset of every row, the space a menu item keeps around its
    /// highlight.
    static let inset: CGFloat = 6

    /// The plugin's default `font=Menlo size=12`, in the system monospaced
    /// design.
    static let monospaced = Font.system(size: 12, design: .monospaced)

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            sections
        }
        .font(tableRendering ? Self.monospaced : .body)
    }

    private var sections: some View {
        let shown = snapshot.activeManagers.filter(isExpanded).flatMap(\.packages)
        let columns = tableRendering ? ColumnWidths(shown) : nil
        return ForEach(Array(snapshot.activeManagers.enumerated()), id: \.element.id) { index, manager in
            if index > 0 {
                Divider()
            }
            sectionHeader(manager)
            if isExpanded(manager) {
                ForEach(manager.packages) { package in
                    packageRow(package, manager: manager, columns: columns)
                }
                if !manager.packages.isEmpty {
                    if groupByManager {
                        Divider()
                    }
                    upgradeAllRow(manager)
                }
                ForEach(Array(manager.errors.enumerated()), id: \.offset) { _, error in
                    Divider()
                    errorLine(error)
                }
            }
        }
    }

    // MARK: Section header.

    @ViewBuilder
    private func sectionHeader(_ manager: ManagerOutdated) -> some View {
        if groupByManager {
            Button {
                toggle(manager)
            } label: {
                headerLabel(manager)
            }
            .buttonStyle(MenuRowButtonStyle())
        } else {
            headerLabel(manager)
                .foregroundStyle(.secondary)
                .padding(.horizontal, Self.inset)
        }
    }

    private func headerLabel(_ manager: ManagerOutdated) -> some View {
        HStack(spacing: 6) {
            if groupByManager, !manager.errors.isEmpty {
                Image(systemName: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
                    .help("\(manager.errors.count) error\(manager.errors.count > 1 ? "s" : "")")
            }
            // SwiftBar's header: the manager id in table mode, its name
            // otherwise. The badge carries the count.
            Text(tableRendering ? manager.id : manager.name)
                .font(tableRendering ? Self.monospaced : .body)
            Spacer(minLength: 8)
            if !manager.packages.isEmpty {
                CountBadge(count: manager.packages.count)
            }
            if groupByManager {
                Image(systemName: isExpanded(manager) ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12)
            }
        }
    }

    // MARK: Package rows.

    /// One package: a click upgrades it, like a line of the plugin's menu.
    private func packageRow(
        _ package: OutdatedPackage, manager: ManagerOutdated, columns: ColumnWidths?
    ) -> some View {
        let versions = VersionPair(package)
        let line = columns.map { versions.alignedLine(name: package.displayName, columns: $0) }
            ?? versions.line(name: package.displayName)
        let command = store.commandLine(
            MPMService.upgradeOneArguments(managerID: manager.id, packageID: package.id)
        )
        let upgrading = store.isUpgrading(.package(managerID: manager.id, packageID: package.id))
        return Button {
            // The row of the running upgrade stays enabled, to keep its
            // spinner out of the dimmed look: a click on it does nothing.
            guard !upgrading else {
                return
            }
            store.upgradePackage(package, manager: manager)
        } label: {
            HStack(spacing: 8) {
                Text(line)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 8)
                if upgrading {
                    UpgradeSpinner()
                } else {
                    Image(systemName: "arrow.up.circle")
                        .font(.body)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(MenuRowButtonStyle())
        .disabled(store.activeJob?.isRunning == true && !upgrading)
        // The full versions when the cut removed some, the command a click
        // runs, and where an Option-click runs it instead.
        .help([versions.tooltip, command, optionClickHint].compactMap { $0 }.joined(separator: "\n"))
    }

    private var optionClickHint: String {
        upgradeInTerminal ? "Option-click runs it in the panel." : "Option-click runs it in Terminal."
    }

    private func upgradeAllRow(_ manager: ManagerOutdated) -> some View {
        let upgrading = store.isUpgrading(.manager(manager.id))
        return Button {
            guard !upgrading else {
                return
            }
            store.upgradeAll(manager: manager)
        } label: {
            Label {
                Text("Upgrade all \(manager.id) packages")
            } icon: {
                if upgrading {
                    UpgradeSpinner()
                } else {
                    Image(systemName: "arrow.up.square.fill")
                        .foregroundStyle(.blue)
                }
            }
        }
        .buttonStyle(MenuRowButtonStyle())
        .font(.body)
        .disabled(store.activeJob?.isRunning == true && !upgrading)
        .help(store.commandLine(MPMService.upgradeManagerArguments(managerID: manager.id)))
    }

    private func errorLine(_ error: String) -> some View {
        Text(error.trimmingCharacters(in: .whitespacesAndNewlines))
            .font(Self.monospaced)
            .foregroundStyle(.red)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(idealWidth: PanelView.wrappingWidth, maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Self.inset)
    }

    // MARK: Accordion state.

    private var expandedIDs: Set<String> {
        Set(expandedManagers.split(separator: ",").map(String.init))
    }

    private func isExpanded(_ manager: ManagerOutdated) -> Bool {
        !groupByManager || expandedIDs.contains(manager.id)
    }

    private func toggle(_ manager: ManagerOutdated) {
        var ids = expandedIDs
        if ids.contains(manager.id) {
            ids.remove(manager.id)
        } else {
            ids.insert(manager.id)
        }
        expandedManagers = ids.sorted().joined(separator: ",")
    }
}

/// The two version cells of a package row, cut and colored the way the plugin
/// renders them: gray common prefix, red installed suffix, green latest suffix.
struct VersionPair {
    let installed: AttributedString
    let latest: AttributedString
    /// The installed version as shown, after the cut, without colors.
    let installedText: String
    /// Both full versions, when the cut removed characters from either.
    let tooltip: String?

    init(_ package: OutdatedPackage) {
        // The plugin's placeholder for an installed version mpm cannot tell.
        let fullOld = package.installedVersion ?? "?"
        let fullNew = package.latestVersion
        let (old, new) = VersionDiff.elide(fullOld, fullNew)
        let split = VersionDiff.split(old, new)
        installed = old.isEmpty ? AttributedString() : Self.cell(split.prefix, split.oldSuffix, .versionOld)
        latest = new.isEmpty ? AttributedString() : Self.cell(split.prefix, split.newSuffix, .versionNew)
        installedText = old
        tooltip = old == fullOld && new == fullNew ? nil : "\(fullOld) → \(fullNew)"
    }

    /// A row of the plugin's standard rendering: the name, two spaces, then
    /// the versions around the arrow.
    func line(name: String) -> AttributedString {
        AttributedString(name + "  ") + installed + AttributedString(" → ") + latest
    }

    /// A row of the plugin's aligned table: the name padded to its column,
    /// two spaces, the installed version flush right in its column, then the
    /// arrow and the latest version. In a monospace font the padding lines up
    /// the arrows of every row.
    func alignedLine(name: String, columns: ColumnWidths) -> AttributedString {
        let nameGap = String(repeating: " ", count: max(0, columns.name - name.count) + 2)
        let versionGap = String(repeating: " ", count: max(0, columns.installed - installedText.count))
        return AttributedString(name + nameGap + versionGap) + installed + AttributedString(" → ") + latest
    }

    private static func cell(_ prefix: String, _ suffix: String, _ color: Color) -> AttributedString {
        var head = AttributedString(prefix)
        head.swiftUI.foregroundColor = .secondary
        var tail = AttributedString(suffix)
        tail.swiftUI.foregroundColor = color
        return head + tail
    }
}

/// Widths of the aligned columns of the package rows, in characters of the
/// monospace font: the widest package name and the widest installed version.
struct ColumnWidths {
    let name: Int
    let installed: Int

    init(_ packages: [OutdatedPackage]) {
        name = packages.map(\.displayName.count).max() ?? 0
        installed = packages.map { VersionPair($0).installedText.count }.max() ?? 0
    }
}

extension Color {
    /// Red of the installed version's suffix. On a light background mpm's
    /// plugin swaps `systemRed`, too pale there, for `#af0000`.
    static let versionOld = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark ? .systemRed : NSColor(srgbRed: 0xAF / 255, green: 0, blue: 0, alpha: 1)
    })

    /// Green of the latest version's suffix: the plugin's `#006600` on a light
    /// background and `#00ff00` on a dark one.
    static let versionNew = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.isDark
            ? NSColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)
            : NSColor(srgbRed: 0, green: 0x66 / 255, blue: 0, alpha: 1)
    })
}

private extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}


/// Sizes its only child to the child's ideal size, widened to `minWidth` and
/// capped at `maxHeight`, whatever size the parent proposes. Its minimum,
/// ideal and maximum sizes are then the same, so a window sized to the minimum
/// of its content still shows a scroll view in full.
struct IdealSizeLayout: Layout {
    let minWidth: CGFloat
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else {
            return .zero
        }
        let ideal = child.sizeThatFits(.unspecified)
        return CGSize(width: max(ideal.width, minWidth), height: min(ideal.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// Keeps the window of the panel hanging from the menu bar when its content
/// changes height.
///
/// `MenuBarExtra` resizes its window to the content, but keeps the bottom edge
/// in place, the way AppKit resizes a window. When the content shrinks, as when
/// the console of an upgrade closes or its log folds, the panel drops away from
/// the menu bar and leaves a gap above it. This puts the top edge back where it
/// was when the panel opened.
struct PanelWindowAnchor: NSViewRepresentable {
    func makeNSView(context: Context) -> AnchorView {
        AnchorView()
    }

    func updateNSView(_ view: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        /// The top edge of the open panel, `nil` while it is closed: the
        /// panel opens at a new place, which must not be overridden.
        private var top: CGFloat?
        private var observers: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            top = nil
            guard let window else {
                return
            }
            let center = NotificationCenter.default
            // The panel becomes key once `MenuBarExtra` placed it under its item.
            observers.append(center.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.top = self?.window?.frame.maxY
                }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didResignKeyNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.top = nil
                }
            })
            observers.append(center.addObserver(
                forName: NSWindow.didResizeNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.keepTop()
                }
            })
        }

        private func keepTop() {
            guard let window, let top, abs(window.frame.maxY - top) > 0.5 else {
                return
            }
            window.setFrameOrigin(NSPoint(x: window.frame.minX, y: top - window.frame.height))
        }
    }
}

/// SwiftBar's count badge on a section header.
struct CountBadge: View {
    let count: Int

    var body: some View {
        Text(verbatim: "\(count)")
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .background(Capsule().fill(.quaternary))
    }
}

/// The spinner that takes the place of an upgrade icon while the panel runs
/// that upgrade. The frame matches the icon, so the row keeps its height.
struct UpgradeSpinner: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
            .frame(width: 16, height: 16)
            .help("Upgrading…")
    }
}

/// A full-width row that highlights under the pointer, like a menu item. The
/// highlight is a light tint, so the colors of a version diff stay readable.
struct MenuRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovered = false

        var body: some View {
            let highlighted = isEnabled && (isHovered || configuration.isPressed)
            configuration.label
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, OutdatedList.inset)
                .padding(.vertical, 2)
                .opacity(isEnabled ? 1 : 0.4)
                .background(
                    RoundedRectangle(cornerRadius: 5)
                        .fill(highlighted ? Color.accentColor.opacity(0.2) : Color.clear)
                )
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}
