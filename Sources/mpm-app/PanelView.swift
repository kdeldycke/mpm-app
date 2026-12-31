import AppKit
import MPMKit
import OSLog
import SwiftUI

/// The menubar panel: manager sections of outdated packages, upgrade actions,
/// inline console, and footer status.
struct PanelView: View {
    @Environment(AppStore.self) private var store
    /// Optional, so that a host without an updater, like the renderer of
    /// `tools/`, shows the panel without its update row.
    @Environment(AppUpdater.self) private var updater: AppUpdater?
    @Environment(\.openSettings) private var openSettings
    @AppStorage(PrefKey.upgradeInTerminal) private var upgradeInTerminal = false
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true
    /// The text of the search field, which filters the package list.
    @State private var query = ""
    /// Size of the package list before the search, which the list keeps
    /// during the search.
    @State private var listSize: CGSize?
    /// The columns of the aligned table of the list, which the rows outside it
    /// take too: see `columns`.
    @State private var listColumns: ColumnWidths?

    /// The text of the search field, when it holds a word to search for.
    private var search: String? {
        query.contains { !$0.isWhitespace } ? query : nil
    }

    /// Narrowest the panel gets. The package table widens it to fit.
    static let minimumWidth: CGFloat = 400

    /// Width at which long text wraps, so that it never widens the panel.
    static let wrappingWidth: CGFloat = 380

    /// Tallest the package list gets before it scrolls.
    static let maxListHeight: CGFloat = 560

    /// Side of the shape of the icon of the app in the header: the height of
    /// the search field beside it.
    private static var iconSize: CGFloat {
        SearchField.height
    }

    /// The columns of the aligned table, when it is on, for the rows outside
    /// the list: the update row of the app above it and the report of an
    /// upgrade under it. The list makes room for these rows in its own columns,
    /// so that the arrows of the whole panel line up. With no list, these rows
    /// alone decide.
    private var columns: ColumnWidths? {
        tableRendering ? listColumns ?? outsideColumns : nil
    }

    /// The columns that the rows outside the list need. Until the report of an
    /// upgrade comes, the packages that it upgrades stand in for its rows: the
    /// arrows then move when the console opens, and stay when the upgrade ends.
    private var outsideColumns: ColumnWidths {
        let update = updater?.pendingUpdate.map(updatePackage)
        let columns = ColumnWidths([update].compactMap { $0 })
        guard let job = store.activeJob else {
            return columns
        }
        let rows = job.report.map { ColumnWidths($0.changes) } ?? ColumnWidths(packages(of: job.target))
        return columns.union(rows.inReport)
    }

    /// The outdated packages that an upgrade of `target` upgrades.
    private func packages(of target: UpgradeTarget) -> [OutdatedPackage] {
        let managers = store.snapshot?.managers ?? []
        switch target {
        case .everything:
            return managers.flatMap(\.packages)
        case .manager(let managerID):
            return managers.filter { $0.id == managerID }.flatMap(\.packages)
        case .package(let managerID, let packageID):
            return managers.filter { $0.id == managerID }.flatMap(\.packages).filter { $0.id == packageID }
        }
    }

    /// Part of the side of the icon of the app that its shape fills:
    /// `docs/assets/app-icon-1024.png` draws its shape in the middle 824 of its
    /// 1024 pixels, and leaves the rest transparent.
    private static let iconShapeRatio: CGFloat = 824.0 / 1024

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(10)
            if let update = updater?.pendingUpdate {
                Divider()
                appUpdateRow(update)
            }
            Divider()
            content
                .onPreferenceChange(ColumnWidthsKey.self) { columns in
                    listColumns = columns
                }
            if let job = store.activeJob {
                Divider()
                ConsoleView(job: job, columns: columns)
            }
            Divider()
            footer
                .padding(10)
        }
        .frame(minWidth: Self.minimumWidth)
        // The `MenuBarExtra` window takes the minimum size of the panel. A frame
        // with a minimum width reports that minimum even when the package table
        // is wider, and the window would cut the table on both sides. The ideal
        // width, fixed here, follows the widest row.
        .fixedSize(horizontal: true, vertical: false)
        // Like a menu, the panel draws no focus ring on its buttons.
        .focusEffectDisabled()
        .background(PanelWindowAnchor())
    }

    private var header: some View {
        // The touch area of the refresh button stops at the search field: see
        // `TouchTarget`.
        HStack(spacing: (TouchTarget.side - PackageRowLabel.iconWidth) / 2) {
            HStack(spacing: 8) {
                appIcon
                SearchField(text: $query, prompt: "Search")
                    // Nothing to search before the first check, or once every
                    // package is up to date. A search typed before then stays
                    // open to a change, since it hides the errors.
                    .disabled(query.isEmpty && (store.snapshot?.totalOutdated ?? 0) == 0)
            }
            if store.isRefreshing {
                StopSpinner(name: "Stop the check", stop: store.cancelRefresh)
            } else {
                Button(action: refresh) {
                    Image(systemName: "arrow.clockwise")
                        .frame(width: PackageRowLabel.iconWidth)
                }
                .buttonStyle(.borderless)
                .touchTarget(perform: refresh)
                .help("Check for outdated packages now")
                .accessibilityLabel("Refresh")
            }
        }
        .padding(.trailing, OutdatedList.inset)
    }

    /// The icon of the app, in the place of a title, which opens the *About*
    /// pane of the Settings. A program outside a bundle, like a `swift run`
    /// build, gets the generic icon of macOS.
    private var appIcon: some View {
        let canvas = Self.iconSize / Self.iconShapeRatio
        return Button(action: showAbout) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: canvas, height: canvas)
                // A frame smaller than the image: the transparent margin of
                // the icon spills over it, and the shape lines up with the
                // padding of the header.
                .frame(width: Self.iconSize, height: Self.iconSize)
        }
        .buttonStyle(.plain)
        .touchTarget(perform: showAbout)
        .help("About mpm.app")
        .accessibilityLabel("About mpm.app")
    }

    private func refresh() {
        Task {
            await store.refresh()
        }
    }

    /// The update of mpm.app that waits for the user, drawn like the row of an
    /// outdated package: see `PendingUpdate`. A click brings the alert of
    /// Sparkle to the front.
    private func appUpdateRow(_ update: PendingUpdate) -> some View {
        let package = updatePackage(update)
        let versions = VersionPair(package)
        return Button {
            updater?.checkForUpdates()
        } label: {
            PackageRowLabel(line: versions.row(name: package.displayName, columns: columns))
        }
        .buttonStyle(BandButtonStyle())
        .font(tableRendering ? OutdatedList.monospaced : .body)
        .help(
            [versions.tooltip, "Self-update mpm.app to its latest version"].compactMap { $0 }.joined(separator: "\n")
        )
        // The name that tools/sparkle_update.py presses.
        .accessibilityLabel("Update mpm.app")
    }

    /// The update of the app, as a row of the package list reads it.
    private func updatePackage(_ update: PendingUpdate) -> OutdatedPackage {
        OutdatedPackage(
            id: "mpm.app", name: nil, installedVersion: updater?.installedVersion, latestVersion: update.version
        )
    }

    @ViewBuilder
    private var content: some View {
        if store.binaryPath == nil {
            failureBand(
                AppStore.noBinaryMessage,
                CommandFailure(
                    reason:
                        "Run tools/vendor_mpm.py, or point the \(MPMBinary.overrideVariable) environment variable at an mpm binary."
                )
            )
        } else if let snapshot = store.snapshot {
            if snapshot.totalOutdated == 0, snapshot.totalErrors == 0 {
                allCaughtUp(snapshot)
            } else {
                // The MenuBarExtra window gives the panel its minimum height,
                // and a ScrollView has none: without this layout the list
                // collapses to nothing between the header and the footer.
                IdealSizeLayout(minWidth: Self.minimumWidth, maxHeight: Self.maxListHeight) {
                    EdgeScrollView { scrollBarWidth in
                        OutdatedList(
                            snapshot: snapshot, search: search, outsideColumns: outsideColumns,
                            scrollBarWidth: scrollBarWidth
                        )
                        .padding(.vertical, OutdatedList.spacing)
                    }
                    // A search keeps the list at its size from before the
                    // search, scroll bar included. MenuBarExtra moves its
                    // window when it resizes it, and at each key press the
                    // panel would jump under the pointer, or slip under the
                    // menu bar while it grows.
                    .frame(
                        minWidth: search == nil ? nil : listSize?.width,
                        minHeight: search == nil ? nil : listSize?.height
                    )
                }
                .onGeometryChange(for: CGSize.self) { proxy in
                    proxy.size
                } action: { size in
                    // During a search the size only grows, which a match in a
                    // folded section can ask for: it never shrinks back before
                    // the search ends.
                    guard search != nil, let held = listSize else {
                        listSize = size
                        return
                    }
                    listSize = CGSize(width: max(held.width, size.width), height: max(held.height, size.height))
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
                Button("Check now", action: refresh)
                    .touchTarget(perform: refresh)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
        }
        if let failure = store.lastRefreshError {
            Divider()
            failureBand("The check failed.", failure)
        }
        if let failure = store.terminalError {
            Divider()
            failureBand("Could not open a terminal.", failure)
        }
    }

    private func allCaughtUp(_ snapshot: OutdatedSnapshot) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "checkmark.seal")
                .font(.largeTitle)
                .foregroundStyle(Color.readableGreen)
            Text("You're all caught up.")
                .font(.headline)
            Text("\(snapshot.managers.count) manager\(snapshot.managers.count == 1 ? "" : "s") checked")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
    }

    /// What went wrong, in a band like the console of an upgrade.
    private func failureBand(_ title: String, _ failure: CommandFailure) -> some View {
        CommandFailureView(title: title, failure: failure)
            .font(.subheadline.weight(.medium))
            .wrapsInPanel()
            .padding(OutdatedList.margin)
            .background(ConsoleView.background)
    }

    private var footer: some View {
        // The tops line up: on first baselines, the text of the buttons pulls
        // the first line of the status below their top edge.
        HStack(alignment: .top) {
            // Redrawn every minute, so the relative times stay true while the
            // panel stays open.
            TimelineView(.everyMinute) { _ in
                VStack(alignment: .leading, spacing: 2) {
                    if let generatedAt = store.snapshot?.generatedAt {
                        Text("Last check \(generatedAt, format: .relative(presentation: .named))")
                    }
                    if store.isRefreshing {
                        // The first check says so in the place of the list.
                        if store.snapshot != nil {
                            Text("Checking now…")
                        }
                    } else if let nextCheck = store.nextCheck {
                        Text("Next check \(nextCheck, format: .relative(presentation: .named))")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            // A lone line, like the next check after a first one that failed,
            // centers on the buttons.
            .frame(maxHeight: .infinity, alignment: .leading)
            Spacer()
            // The biggest action of the panel spells itself out, beside the
            // icon of the "Upgrade all" rows: see AGENTS.md. The gear and the
            // power symbol need no label.
            Button(action: upgradeEverything) {
                HStack(spacing: 6) {
                    if store.isUpgrading(.everything) {
                        UpgradeSpinner(stops: store.canStop(.everything))
                    } else {
                        UpgradeAllIcon()
                    }
                    Text("Upgrade everything")
                }
            }
            .touchTarget(perform: upgradeEverything)
            .disabled(upgradeEverythingBlocked)
            .help(upgradeEverythingTooltip)
            .modifier(UpgradeStop())
            .contextMenu {
                UpgradeMenu(
                    command: store.upgradeEverythingCommandLine,
                    blocked: upgradeEverythingBlocked
                ) { inTerminal in
                    store.upgradeEverything(inTerminal: inTerminal)
                }
            }
            Button(action: showSettings) {
                Image(systemName: "gearshape")
            }
            .touchTarget(perform: showSettings)
            .help("Settings")
            .accessibilityLabel("Settings")
            Button(action: quit) {
                Image(systemName: "power")
            }
            .touchTarget(perform: quit)
            .help("Quit mpm.app")
            .accessibilityLabel("Quit")
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func upgradeEverything() {
        store.upgradeEverything()
    }

    private func showSettings() {
        presentSettings(on: nil)
    }

    private func showAbout() {
        presentSettings(on: .about)
    }

    private func presentSettings(on pane: SettingsPane?) {
        SettingsWindow.present(openSettings, pane: pane, on: PanelWindowAnchor.window?.screen)
        // Like a menu after a pick, the panel closes, so it never covers the
        // Settings. By itself, its window leaves the screen only once it is no
        // longer the key window.
        PanelWindowAnchor.close()
    }

    private func quit() {
        NSApp.terminate(nil)
    }

    /// Whether *Upgrade everything* and its shortcut menu wait: an upgrade
    /// runs in the panel, an upgrade of everything runs in a terminal, no
    /// package is outdated, or the Settings block every manager. Unlike the
    /// rows of the packages, the button has no guard of its own: a click
    /// would start a second upgrade.
    private var upgradeEverythingBlocked: Bool {
        store.isJobRunning || store.isUpgrading(.everything) || (store.snapshot?.totalOutdated ?? 0) == 0
            || store.upgradeEverythingCommandLine == nil
    }

    /// The command that *Upgrade everything* runs, and where an Option-click
    /// runs it, or why the button is off when it has no command.
    private var upgradeEverythingTooltip: String {
        guard let command = store.upgradeEverythingCommandLine else {
            return AppStore.noManagerMessage
        }
        return UpgradeTooltip.text(command, upgradeInTerminal: upgradeInTerminal)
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
///
/// A search shows the packages that match it, in sections that do not fold.
struct OutdatedList: View {
    @Environment(AppStore.self) private var store
    @AppStorage(PrefKey.expandedManagers) private var expandedManagers = ""
    @AppStorage(PrefKey.groupByManager) private var groupByManager = false
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true
    @AppStorage(PrefKey.upgradeInTerminal) private var upgradeInTerminal = false

    let snapshot: OutdatedSnapshot
    /// The text of the search field, when it holds a word: the list then shows
    /// the packages that match it, and nothing else.
    var search: String?
    /// The columns that the rows outside the list need: see
    /// `PanelView.columns`.
    let outsideColumns: ColumnWidths
    /// Width of the scroll bar that covers the right edge of the list, or zero:
    /// see `EdgeScrollView`.
    let scrollBarWidth: CGFloat

    /// Horizontal inset of every row, the space a menu item keeps around its
    /// highlight.
    static let inset: CGFloat = 6

    /// Space between the edges of the panel and the list.
    static let margin: CGFloat = 10

    /// Space between the parts of a section header, like its count badge and
    /// the icon column.
    static let headerSpacing: CGFloat = 6

    /// The plugin's default `font=Menlo size=12`, in the system monospaced
    /// design.
    static let monospaced = Font.system(size: monospacedSize, design: .monospaced)

    /// Height of one line of `monospaced`: SwiftUI gives a line of the font
    /// the height that AppKit gives it.
    static let monospacedLineHeight = NSLayoutManager().defaultLineHeight(
        for: .monospacedSystemFont(ofSize: monospacedSize, weight: .regular)
    )

    /// Size of `monospaced`, in points.
    private static let monospacedSize: CGFloat = 12

    /// Gap between the rows and the dividers of the list. The panel puts the
    /// same gap above the first row and below the last one, between them and
    /// its own dividers.
    static let spacing: CGFloat = 2

    /// Space between the rows and the right edge of the panel: a scroll bar
    /// wider than the margin never covers the highlight of a row.
    private var trailingMargin: CGFloat {
        max(Self.margin, scrollBarWidth)
    }

    /// Inset of every row at its right end. It gives back what the scroll bar
    /// takes past the margin, so the icons never leave the icon column.
    private var trailingInset: CGFloat {
        Self.margin + Self.inset - trailingMargin
    }

    var body: some View {
        let columns = tableColumns
        VStack(alignment: .leading, spacing: Self.spacing) {
            if let search {
                results(search, columns: columns)
            } else {
                sections(columns: columns)
            }
        }
        .font(tableRendering ? Self.monospaced : .body)
        .padding(.leading, Self.margin)
        .padding(.trailing, trailingMargin)
        .preference(key: ColumnWidthsKey.self, value: columns)
    }

    /// The columns of the aligned table, when it is on: they fit the packages
    /// that the list shows, and the rows outside it. A search takes the columns
    /// of the whole list, so the arrows stay in place at each key press.
    private var tableColumns: ColumnWidths? {
        guard tableRendering else {
            return nil
        }
        let managers = search == nil ? snapshot.activeManagers.filter(isExpanded) : snapshot.activeManagers
        return ColumnWidths(managers.flatMap(\.packages)).union(outsideColumns)
    }

    private func sections(columns: ColumnWidths?) -> some View {
        ForEach(Array(snapshot.activeManagers.enumerated()), id: \.element.id) { index, manager in
            if index > 0 {
                sectionDivider
            }
            sectionHeader(manager)
            if isExpanded(manager) {
                sectionRows(manager, columns: columns, complete: true)
            }
        }
    }

    /// The rows of an unfolded section: its packages, then its "Upgrade all"
    /// row and its errors when the section is complete. A search that hides
    /// some of the packages leaves both out: the "Upgrade all" row would also
    /// upgrade the hidden packages.
    @ViewBuilder
    private func sectionRows(_ manager: ManagerOutdated, columns: ColumnWidths?, complete: Bool) -> some View {
        ForEach(manager.packages) { package in
            packageRow(package, manager: manager, columns: columns)
        }
        if complete {
            if !manager.packages.isEmpty {
                upgradeAllRow(manager)
            }
            ForEach(Array(manager.errors.enumerated()), id: \.offset) { _, error in
                Divider()
                errorLine(error)
            }
        }
    }

    /// The packages that match the search, under the header of their manager,
    /// in the columns of the whole list: see `tableColumns`.
    @ViewBuilder
    private func results(_ search: String, columns: ColumnWidths?) -> some View {
        let managers = snapshot.managers(matching: search)
        if managers.isEmpty {
            Text("No outdated package matches the search.")
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
        } else {
            ForEach(Array(managers.enumerated()), id: \.element.id) { index, manager in
                if index > 0 {
                    sectionDivider
                }
                plainHeader(manager)
                // Complete when the search hides none of the packages of the
                // manager. Its errors never show: they match no search.
                sectionRows(
                    manager,
                    columns: columns,
                    complete: snapshot.managers.first { $0.id == manager.id }?.packages == manager.packages
                )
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
                headerLabel(manager, foldable: true)
            }
            .buttonStyle(MenuRowButtonStyle(trailingInset: trailingInset))
        } else {
            plainHeader(manager)
        }
    }

    /// The line between two sections, across the whole panel like the lines
    /// above and below the list.
    private var sectionDivider: some View {
        Divider()
            .padding(.leading, -Self.margin)
            .padding(.trailing, -trailingMargin)
    }

    /// The header of a section that does not fold. It takes no taps, but it
    /// takes the height of the rows, like the header of a section that folds.
    /// Its badge also keeps the place it has beside a chevron: the icon column
    /// holds controls only, and a search moves no badge.
    private func plainHeader(_ manager: ManagerOutdated) -> some View {
        headerLabel(manager, foldable: false)
            .foregroundStyle(.secondary)
            .modifier(RowHeight())
            .padding(.leading, Self.inset)
            .padding(.trailing, trailingInset + PackageRowLabel.iconWidth + Self.headerSpacing)
    }

    private func headerLabel(_ manager: ManagerOutdated, foldable: Bool) -> some View {
        HStack(spacing: Self.headerSpacing) {
            if foldable, !manager.errors.isEmpty {
                ErrorTriangle()
                    .help("\(manager.errors.count) error\(manager.errors.count > 1 ? "s" : "")")
            }
            // SwiftBar's header: the manager id in table mode, its name
            // otherwise. The badge carries the count. The semibold system font
            // sets it apart from the package rows, in the font of the table.
            Text(tableRendering ? manager.id : manager.name)
                .font(.body.weight(.semibold))
            Spacer(minLength: 8)
            if !manager.packages.isEmpty {
                CountBadge(count: manager.packages.count)
            }
            if foldable {
                FoldChevron(expanded: isExpanded(manager), width: PackageRowLabel.iconWidth)
            }
        }
    }

    // MARK: Package rows.

    /// One package: a click upgrades it, like a line of the plugin's menu.
    private func packageRow(
        _ package: OutdatedPackage, manager: ManagerOutdated, columns: ColumnWidths?
    ) -> some View {
        let versions = VersionPair(package)
        let command = store.commandLine(
            MPMService.upgradeOneArguments(managerID: manager.id, packageID: package.id)
        )
        let target = UpgradeTarget.package(managerID: manager.id, packageID: package.id)
        let upgrading = store.isUpgrading(target)
        return Button {
            // The row of the running upgrade stays enabled, to keep its
            // spinner out of the dimmed look: a click beside the spinner does
            // nothing.
            guard !upgrading else {
                return
            }
            store.upgradePackage(package, manager: manager)
        } label: {
            PackageRowLabel(
                line: versions.row(name: package.displayName, columns: columns),
                upgrading: upgrading,
                stops: store.canStop(target)
            )
        }
        .buttonStyle(MenuRowButtonStyle(trailingInset: trailingInset))
        .disabled(store.isJobRunning && !upgrading)
        // The full versions when the cut removed some, the command a click
        // runs behind the prompt, and where an Option-click runs it instead.
        .help(
            [versions.tooltip, UpgradeTooltip.text(command, upgradeInTerminal: upgradeInTerminal)]
                .compactMap { $0 }.joined(separator: "\n")
        )
        .modifier(UpgradeStop())
        .contextMenu {
            UpgradeMenu(
                command: command,
                versions: versions.tooltip,
                blocked: store.isJobRunning || upgrading
            ) { inTerminal in
                store.upgradePackage(package, manager: manager, inTerminal: inTerminal)
            }
        }
    }

    private func upgradeAllRow(_ manager: ManagerOutdated) -> some View {
        let upgrading = store.isUpgrading(.manager(manager.id))
        let command = store.commandLine(MPMService.upgradeManagerArguments(managerID: manager.id))
        return Button {
            guard !upgrading else {
                return
            }
            store.upgradeAll(manager: manager)
        } label: {
            // The label, then the icon in the icon column of the package
            // rows above it.
            HStack(spacing: 8) {
                Text("Upgrade all \(manager.id) packages")
                Spacer(minLength: 8)
                if upgrading {
                    UpgradeSpinner(stops: store.canStop(.manager(manager.id)))
                } else {
                    // Gray like the up arrow of a package row: blue marks
                    // the *About* pane. See AGENTS.md.
                    UpgradeAllIcon()
                        .foregroundStyle(.secondary)
                }
            }
        }
        .buttonStyle(MenuRowButtonStyle(trailingInset: trailingInset))
        .font(.body)
        .disabled(store.isJobRunning && !upgrading)
        .help(UpgradeTooltip.text(command, upgradeInTerminal: upgradeInTerminal))
        .modifier(UpgradeStop())
        .contextMenu {
            UpgradeMenu(command: command, blocked: store.isJobRunning || upgrading) { inTerminal in
                store.upgradeAll(manager: manager, inTerminal: inTerminal)
            }
        }
    }

    private func errorLine(_ error: String) -> some View {
        Text(error.trimmingCharacters(in: .whitespacesAndNewlines))
            .font(Self.monospaced)
            .foregroundStyle(Color.readableRed)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .wrapsInPanel()
            .modifier(RowHeight(lineHeight: Self.monospacedLineHeight))
            .padding(.leading, Self.inset)
            .padding(.trailing, trailingInset)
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
///
/// In the report of an upgrade, a package can have one version only, which then
/// takes the color of its cell: red for the version that the upgrade removed,
/// green for the one that it installed.
struct VersionPair {
    let installed: AttributedString
    private(set) var latest: AttributedString
    /// The installed version as shown, after the cut, without colors.
    let installedText: String
    /// Both full versions, when the cut removed characters from either.
    let tooltip: String?

    init(_ package: OutdatedPackage) {
        // The plugin's placeholder for an installed version mpm cannot tell.
        self.init(package.installedVersion ?? "?", package.latestVersion)
    }

    init(_ change: ChangeReport.Change) {
        self.init(change.fromVersion ?? "", change.toVersion ?? "")
        // A version that stays shows once.
        if change.fromVersion == change.toVersion {
            latest = AttributedString()
        }
    }

    private init(_ fullOld: String, _ fullNew: String) {
        let (old, new) = VersionDiff.elide(fullOld, fullNew)
        let split = VersionDiff.split(old, new)
        installed = old.isEmpty ? AttributedString() : Self.cell(split.prefix, split.oldSuffix, .versionOld)
        latest = new.isEmpty ? AttributedString() : Self.cell(split.prefix, split.newSuffix, .versionNew)
        installedText = old
        tooltip = old == fullOld && new == fullNew ? nil : "\(fullOld) → \(fullNew)"
    }

    /// The row of a package: in the columns of the aligned table when it is
    /// on, and in the plugin's standard rendering otherwise.
    ///
    /// - Parameter indent: How much further right than the names of the list
    ///   this name starts in the table, in points.
    func row(name: String, columns: ColumnWidths?, indent: CGFloat = 0) -> AttributedString {
        columns.map { alignedLine(name: name, columns: $0, indent: indent) } ?? line(name: name)
    }

    /// A row of the plugin's standard rendering: the name, two spaces, then
    /// the versions around the arrow. A lone version has no arrow.
    private func line(name: String) -> AttributedString {
        let arrow = installed.characters.isEmpty || latest.characters.isEmpty ? "" : Self.arrow
        return AttributedString(name + "  ") + installed + AttributedString(arrow) + latest
    }

    /// A row of the plugin's aligned table: the name padded to its column,
    /// two spaces, the installed version flush right in its column, then the
    /// arrow and the latest version. In a monospace font the padding lines up
    /// the arrows of every row. A lone version has no arrow, and stays in its
    /// column. The gap after the name gives back its indent.
    private func alignedLine(name: String, columns: ColumnWidths, indent: CGFloat) -> AttributedString {
        let gapWidth = max(0, columns.name - name.count) + 2
        var nameGap = AttributedString(String(repeating: " ", count: gapWidth))
        if indent != 0 {
            nameGap.swiftUI.kern = -indent / CGFloat(gapWidth)
        }
        let versionGap = String(repeating: " ", count: max(0, columns.installed - installedText.count))
        var arrow = Self.arrow
        if latest.characters.isEmpty {
            arrow = ""
        } else if installed.characters.isEmpty {
            arrow = String(repeating: " ", count: arrow.count)
        }
        return AttributedString(name) + nameGap + AttributedString(versionGap) + installed
            + AttributedString(arrow) + latest
    }

    private static let arrow = " → "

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
struct ColumnWidths: Equatable {
    private(set) var name: Int
    private(set) var installed: Int

    init(_ packages: [OutdatedPackage]) {
        name = packages.map(\.displayName.count).max() ?? 0
        installed = packages.map { VersionPair($0).installedText.count }.max() ?? 0
    }

    init(_ changes: [ChangeReport.Change]) {
        name = changes.map(\.displayName.count).max() ?? 0
        installed = changes.map { VersionPair($0).installedText.count }.max() ?? 0
    }

    /// The columns that the same rows need in the report of an upgrade. Its
    /// names start further right than the names of the list, by
    /// `ChangeReportView.indent`: one more character keeps the gap after the
    /// widest one.
    var inReport: ColumnWidths {
        var columns = self
        columns.name += 1
        return columns
    }

    /// The columns that fit the rows of both.
    func union(_ other: ColumnWidths) -> ColumnWidths {
        var union = self
        union.name = max(name, other.name)
        union.installed = max(installed, other.installed)
        return union
    }
}

extension Color {
    /// Red of the installed version's suffix. On a light background mpm's
    /// plugin swaps `systemRed`, too pale there, for `#af0000`. On a dark one
    /// `#ff7b72` takes its place: `systemRed` reads at 3.5:1 at worst on the
    /// tint of the update row and of a row under the pointer.
    static let versionOld = adaptive(light: NSColor(hex: 0xAF0000), dark: NSColor(hex: 0xFF7B72))

    /// Green of the latest version's suffix: the plugin's `#006600` on a light
    /// background and `#00ff00` on a dark one.
    static let versionNew = adaptive(light: darkGreen, dark: NSColor(hex: 0x00FF00))

    /// Red of an error, of an upgrade that failed and of a package that stays
    /// outdated: the red of `versionOld`. `systemRed` reads at 3.6:1 at best
    /// on a light panel, and at 4.6:1 at worst on a dark one, where the
    /// versions take a lighter red.
    static let readableRed = versionOld

    /// Green of an upgrade that went well: `systemGreen` reads at 2.2:1 at best
    /// on a light panel, where the `#006600` of `versionNew` takes its place.
    static let readableGreen = adaptive(light: darkGreen, dark: .systemGreen)

    /// Orange of a package that went down or that the cooldown holds:
    /// `systemOrange` reads at 2.1:1 at best on the console of a light panel,
    /// and `#944400` at 4.5:1 or more.
    static let readableOrange = adaptive(light: NSColor(hex: 0x944400), dark: .systemOrange)

    /// Teal of an installed package: `systemTeal` reads at 1.9:1 at best on
    /// the console of a light panel, and `#00646e` at 4.5:1 or more.
    static let readableTeal = adaptive(light: NSColor(hex: 0x00646E), dark: .systemTeal)

    private static let darkGreen = NSColor(hex: 0x006600)

    /// `light` in the light appearance, and `dark` in the dark one, where the
    /// system colors read on the panel and on the black console.
    static func adaptive(light: NSColor, dark: NSColor) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                appearance.isDark ? dark : light
            })
    }
}

extension NSColor {
    /// The opaque sRGB color of a hexadecimal notation: `0xAF0000` for
    /// `#af0000`.
    fileprivate convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat(hex >> 16 & 0xFF) / 255,
            green: CGFloat(hex >> 8 & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension NSAppearance {
    /// Whether the appearance is dark rather than light.
    var isDark: Bool {
        bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
}

/// Sizes its only child to the child's ideal size, widened to `minWidth` and
/// capped at `maxHeight`, whatever size the parent proposes. Its minimum,
/// ideal and maximum sizes are then the same, so a window sized to the minimum
/// of its content still shows a scroll view in full.
///
/// A finite width wider than that is taken too: the footer can make the panel
/// wider than the list, and the list then spans the panel, so its lines reach
/// both edges and its buttons line up with the ones of the footer.
struct IdealSizeLayout: Layout {
    let minWidth: CGFloat
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else {
            return .zero
        }
        let ideal = child.sizeThatFits(.unspecified)
        let offered = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 0
        return CGSize(width: max(ideal.width, minWidth, offered), height: min(ideal.height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// A scroll view at the right edge of the panel, whose scroll bar takes the
/// margin there and moves nothing.
///
/// With a mouse, or when the user asks for it in System Settings, a scroll bar
/// takes a strip of its scroll view, and SwiftUI gives the rest to the content:
/// the icons of the rows would then leave the icon column. Here, the content
/// keeps the whole width, and leaves its right margin empty. The bar has the
/// small size of AppKit, whose knob fits in `OutdatedList.margin`.
struct EdgeScrollView<Content: View>: View {
    /// The content, for a scroll bar of the given width over its right edge:
    /// zero with no bar, or with one that floats and hides again.
    @ViewBuilder let content: (_ scrollBarWidth: CGFloat) -> Content

    /// Width of the scroll view, and the one that SwiftUI gives to the content.
    @State private var width: CGFloat = 0
    @State private var contentWidth: CGFloat = 0

    /// Width that SwiftUI takes from the content for a scroll bar.
    private var strip: CGFloat {
        contentWidth == 0 ? 0 : max(0, width - contentWidth)
    }

    var body: some View {
        ScrollView {
            content(strip == 0 ? 0 : NSScroller.scrollerWidth(for: .small, scrollerStyle: .legacy))
                .padding(.trailing, -strip)
                .background(SmallScrollBar())
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { width in
                    contentWidth = width
                }
        }
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            self.width = width
        }
    }
}

/// Gives the scroll view around it a small scroll bar. SwiftUI has no modifier
/// for it: `controlSize` leaves the bar as it is.
private struct SmallScrollBar: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        Finder()
    }

    func updateNSView(_ nsView: NSView, context: Context) {}

    private final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            enclosingScrollView?.verticalScroller?.controlSize = .small
        }
    }
}

/// Keeps the window of the panel hanging from the menu bar, under its icon,
/// and shrinks it to its content.
///
/// macOS places the window of a `MenuBarExtra` from the frame of its status
/// item, which can go stale with a second display: the panel then opens to the
/// side of its icon, or on the other display. This view moves the window under
/// the icon, where `PanelPlacement` finds it, and keeps it there while the
/// window grows and shrinks.
///
/// `MenuBarExtra` grows its window to fit the content and keeps the top edge in
/// place, but it never shrinks the window. When the content gets shorter, as
/// when the console of an upgrade closes or its log folds, the content stays
/// centered in the old frame: the panel drops away from the menu bar, and the
/// transparent band left under it catches the clicks meant for the windows
/// behind. This view sits behind the content, so it has the height of the
/// content: when the window is taller, it lowers the bottom edge of the window
/// to match, and leaves the top edge in place.
struct PanelWindowAnchor: NSViewRepresentable {
    /// The window of the panel, for `close()`.
    @MainActor static weak var window: NSWindow?

    /// Closes the panel the way a click on its icon does, so that the next
    /// click on the icon opens it again.
    ///
    /// On macOS 27, the panel shows while its status item holds an expanded
    /// interface session, a private part of AppKit. A window that only leaves
    /// the screen keeps the session open: the next click on the icon then ends
    /// the session and shows nothing, and the panel opens at the second click.
    /// Where AppKit has no such session, as below macOS 27, the window only
    /// leaves the screen.
    @MainActor static func close() {
        let statusItem = NSSelectorFromString("statusItem")
        let session = NSSelectorFromString("expandedInterfaceSession")
        let cancel = NSSelectorFromString("cancel")
        // One window for each display that shows the icon.
        for statusBarWindow in NSApp.windows where statusBarWindow.className == AnchorView.statusItemWindowClass {
            guard statusBarWindow.responds(to: statusItem),
                let item = statusBarWindow.perform(statusItem)?.takeUnretainedValue() as? NSObject,
                item.responds(to: session),
                let open = item.perform(session)?.takeUnretainedValue() as? NSObject,
                open.responds(to: cancel)
            else {
                continue
            }
            _ = open.perform(cancel)
        }
        window?.orderOut(nil)
    }

    func makeNSView(context: Context) -> AnchorView {
        AnchorView()
    }

    func updateNSView(_ view: AnchorView, context: Context) {}

    final class AnchorView: NSView {
        private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "mpm-app", category: "panel")

        /// Distance from its place under the icon within which the window
        /// stays where macOS put it: from a frame that is right, macOS puts it
        /// a point or two from the edge of the icon.
        private static let slack: CGFloat = 4

        /// The most moves of the window in one opening. Past them, something
        /// else moves the window back each time, and the window stays where
        /// that puts it.
        private static let maxMoves = 20

        /// How long after the panel closes an opening by a finger counts as a
        /// tap on the icon of the open panel, which the panel then undoes.
        ///
        /// On macOS 27, a finger on the menu bar closes the panel, as a tap
        /// outside it does, and `MenuBarAgent` then takes the tap on the icon
        /// for an opening. The panel closes again at once, so that a tap on
        /// the icon closes it, like a click. In the tests on macOS 27.3.1, the
        /// panel opened again 0.05 to 1.37 s after it closed: the limit leaves
        /// room for a slower tap. After any other close, like a tap outside
        /// the panel, a tap on the icon within the limit also closes the panel
        /// at once: a second tap opens it.
        private static let reopenLimit: TimeInterval = 1.5

        /// Where the click that opened the panel landed, which places the
        /// window until the panel closes. Nil while the panel is closed, and
        /// when it opened in another way than a click on its icon.
        private var opening: (pointer: CGPoint, clickOffset: CGFloat?)?
        /// Whether the panel opened in another way than a click on its icon.
        /// The window then takes its place from the frame of the status item,
        /// until the panel closes.
        private var followsStatusItem = false
        private var moves = 0
        private var observers: [NSObjectProtocol] = []
        /// When the panel closed, until it opens again. Nil when it closed to
        /// undo the opening of a tap on its icon: the next tap on the icon
        /// then opens it.
        private var closedAt: Date?
        /// Whether the panel leaves the screen to undo the opening of a tap on
        /// its icon.
        private var undoingReopen = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers = []
            guard let window else {
                return
            }
            PanelWindowAnchor.window = window
            let center = NotificationCenter.default
            // Each opening makes the panel the key window.
            observers.append(
                center.addObserver(
                    forName: NSWindow.didBecomeKeyNotification, object: window, queue: nil
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.panelDidBecomeKey()
                    }
                })
            // macOS places the window again when it resizes it.
            let placeEvents = [
                NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification,
            ]
            for name in placeEvents {
                observers.append(
                    center.addObserver(forName: name, object: window, queue: nil) { [weak self] _ in
                        MainActor.assumeIsolated {
                            self?.keepUnderIcon()
                        }
                    })
            }
            // The frame of the status item can settle under the icon once the
            // panel is open.
            for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
                observers.append(
                    center.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                        guard (note.object as? NSWindow)?.className == Self.statusItemWindowClass else {
                            return
                        }
                        MainActor.assumeIsolated {
                            self?.keepUnderIcon()
                        }
                    })
            }
            observers.append(
                center.addObserver(
                    forName: NSWindow.didResignKeyNotification, object: window, queue: nil
                ) { [weak self] _ in
                    MainActor.assumeIsolated {
                        self?.panelDidResignKey()
                    }
                    // The window leaves the screen once it has resigned.
                    DispatchQueue.main.async {
                        guard let self, self.window?.isVisible != true else {
                            return
                        }
                        self.opening = nil
                        self.followsStatusItem = false
                    }
                })
            // The first opening after the launch makes the window key before this
            // view exists, so the notification of that opening is lost. A window
            // that is already key tells that opening.
            if window.isKeyWindow {
                panelDidBecomeKey()
            }
        }

        /// A click on the icon leaves the pointer in the menu bar: the panel
        /// takes its place from that click, until it closes. Otherwise, the
        /// panel takes its place from the frame of the status item: a tap of a
        /// finger, or a press of an assistive app, leaves the pointer where it
        /// was, which can be over another icon of the menu bar.
        private func panelDidBecomeKey() {
            guard let window else {
                return
            }
            let touch = !PanelInput.shared.openedByClick
            if touch, let closedAt {
                let gap = Date().timeIntervalSince(closedAt)
                if gap < Self.reopenLimit {
                    undoReopen(of: window, closedFor: gap)
                    return
                }
            }
            closedAt = nil
            let pointer = NSEvent.mouseLocation
            let offset = clickOffset()
            moves = 0
            if !touch, placement(of: window, pointer: pointer, clickOffset: offset) != nil {
                opening = (pointer, offset)
                followsStatusItem = false
            } else {
                opening = nil
                followsStatusItem = true
            }
            PanelInput.shared.isTouch = touch
            logOpening(pointer: pointer)
            keepUnderIcon()
        }

        /// Records when the panel closes, for `reopenLimit`. The window leaves
        /// the screen once it is no longer the key window, so each resign
        /// closes the panel. The time is that of the resign, which does not
        /// depend on when the window leaves the screen.
        private func panelDidResignKey() {
            closedAt = undoingReopen ? nil : Date()
            undoingReopen = false
        }

        /// Closes the panel that a tap on its icon opened again, out of sight:
        /// see `reopenLimit`. The window leaves the screen after the
        /// notification that it became key, once the opening ends.
        private func undoReopen(of window: NSWindow, closedFor gap: TimeInterval) {
            Self.log.notice(
                "Closed the panel that a tap on its icon opened again, \(String(format: "%.2f", gap), privacy: .public) s after it closed"
            )
            undoingReopen = true
            window.alphaValue = 0
            DispatchQueue.main.async {
                PanelWindowAnchor.close()
                window.alphaValue = 1
            }
        }

        /// Records how the panel opened, so that a log tells a tap of a finger
        /// from a click: the pointer, the current event, the latest click that
        /// mpm saw, and the time since the last event of each kind in the login
        /// session. The system log of `MenuBarAgent` names the source of each
        /// interaction with the icon, in `com.apple.ec.MenuBar.menu.opened`, to
        /// compare with this line.
        private func logOpening(pointer: CGPoint) {
            // By raw value: the gesture has no case in `CGEventType`. The ages
            // are not exact: on macOS 27.3.1, the age of the last click read
            // 0.85 to 1.14 s when the click came 0.02 s before the opening. They
            // show a difference between a click and a tap, not a delay.
            let kinds: [(String, UInt32)] = [
                ("mouseMoved", 5), ("leftMouseDown", 1), ("leftMouseUp", 2), ("gesture", 29),
            ]
            let since = kinds.compactMap { name, rawValue in
                CGEventType(rawValue: rawValue).map { type in
                    let seconds = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: type)
                    return "\(name) \(String(format: "%.2f", seconds)) s"
                }
            }
            var click = "none"
            if let last = PanelInput.shared.lastClick {
                let age = String(format: "%.2f", Date().timeIntervalSince(last.time))
                click = "\(age) s ago at \(NSStringFromPoint(last.location))"
            }
            let opening = """
                touch \(PanelInput.shared.isTouch), from the status item \(followsStatusItem), \
                pointer \(NSStringFromPoint(pointer)), since \(since.joined(separator: ", ")), \
                click \(click), event \(String(describing: NSApp.currentEvent))
                """
            Self.log.notice("Opened the panel: \(opening, privacy: .public)")
        }

        private func keepUnderIcon() {
            guard let window, window.isVisible, moves < Self.maxMoves, let placement = placement(of: window) else {
                return
            }
            let target = placement.frame
            guard abs(window.frame.minX - target.minX) > Self.slack || abs(window.frame.maxY - target.maxY) > Self.slack
            else {
                return
            }
            moves += 1
            Self.log.notice(
                "Moved the panel from \(String(describing: window.frame), privacy: .public) to \(String(describing: target), privacy: .public), on the \(String(describing: placement.anchor), privacy: .public)"
            )
            window.setFrameTopLeftPoint(NSPoint(x: target.minX, y: target.maxY))
        }

        /// The place of the window in this opening of the panel: from the
        /// click that opened it, or under the frame of the status item.
        private func placement(of window: NSWindow) -> PanelPlacement.Placement? {
            if let opening {
                return placement(of: window, pointer: opening.pointer, clickOffset: opening.clickOffset)
            }
            guard followsStatusItem, let statusItem = Self.statusItemWindow?.frame else {
                return nil
            }
            return PanelPlacement.underStatusItem(
                panel: window.frame, statusItem: statusItem, screens: Self.screens, menuBarHeight: Self.menuBarHeight
            )
        }

        private func placement(
            of window: NSWindow, pointer: CGPoint, clickOffset: CGFloat?
        ) -> PanelPlacement.Placement? {
            PanelPlacement.placement(
                panel: window.frame,
                statusItem: Self.statusItemWindow?.frame,
                pointer: pointer,
                clickOffset: clickOffset,
                screens: Self.screens,
                menuBarHeight: Self.menuBarHeight
            )
        }

        private static var screens: [PanelPlacement.Screen] {
            let separateSpaces = NSScreen.screensHaveSeparateSpaces
            return NSScreen.screens.enumerated().map { index, screen in
                // Without separate Spaces, the first screen alone shows the
                // menu bar.
                PanelPlacement.Screen(
                    frame: screen.frame, visibleFrame: screen.visibleFrame, hasMenuBar: separateSpaces || index == 0
                )
            }
        }

        private static var menuBarHeight: CGFloat {
            NSApp.mainMenu?.menuBarHeight ?? NSStatusBar.system.thickness
        }

        /// The class of the window of the status item.
        fileprivate static let statusItemWindowClass = "NSStatusBarWindow"

        /// The window of the status item: AppKit gives no other way to it from
        /// a `MenuBarExtra`. Its frame is not a reliable test for a point on the
        /// icon: on macOS 27.3.1, it did not contain two clicks that opened the
        /// item.
        private static var statusItemWindow: NSWindow? {
            NSApp.windows.first { $0.className == statusItemWindowClass }
        }

        /// Where in the status item the click that opened the panel landed.
        private func clickOffset() -> CGFloat? {
            guard let event = NSApp.currentEvent,
                event.type == .leftMouseDown || event.type == .leftMouseUp,
                let clicked = event.window, clicked === Self.statusItemWindow
            else {
                return nil
            }
            return event.locationInWindow.x
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            // Out of the layout pass that resized this view: a window resize
            // inside it would lay out the content again, reentrantly.
            DispatchQueue.main.async { [weak self] in
                self?.shrinkWindow()
            }
        }

        private func shrinkWindow() {
            guard let window, let content = window.contentView else {
                return
            }
            let excess = content.bounds.height - frame.height
            guard excess > 0.5 else {
                return
            }
            var frame = window.frame
            frame.origin.y += excess
            frame.size.height -= excess
            window.setFrame(frame, display: true)
        }
    }
}

/// The spinner of a check or of an upgrade that runs: a click on it stops that
/// work. Under the pointer, it turns around the square of the stop button of
/// the console. A finger has no pointer to bring over it, so the square then
/// always shows.
private struct StopSpinner: View {
    /// What a click does, for the tooltip and for VoiceOver.
    let name: String
    /// The height of the touch area: see `TouchTarget`.
    var touchHeight = TouchTarget.side
    let stop: () -> Void

    @AppStorage(PrefKey.showsTouchTargets) private var showsTouchTargets: Bool?
    @State private var hovering = false
    /// When the spinner took the place of the icon that starts the work.
    @State private var shownAt = Date()

    /// Diameter of the hole that the spinner leaves around the square. By
    /// itself, its hole is as wide as the square, whose corners would touch
    /// the spokes.
    private static let hole: CGFloat = 9

    /// Font size that gives the square the size it has in `stop.circle`.
    private static let squareSize: CGFloat = 6

    var body: some View {
        let showsStop = hovering || PanelInput.shared.drawsForTouch(showsTouchTargets: showsTouchTargets)
        Button(action: stopOnPurpose) {
            ProgressView()
                .controlSize(.small)
                // VoiceOver would read a progress indicator, not a button.
                .accessibilityHidden(true)
                .mask {
                    Rectangle()
                        .overlay {
                            Circle()
                                .frame(width: Self.hole, height: Self.hole)
                                .blendMode(.destinationOut)
                                .opacity(showsStop ? 1 : 0)
                        }
                        .compositingGroup()
                }
                .overlay {
                    Image(systemName: "stop.fill")
                        .font(.system(size: Self.squareSize))
                        .opacity(showsStop ? 1 : 0)
                }
                .frame(width: PackageRowLabel.iconWidth)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .onHover { hovering = $0 }
        .touchTarget(perform: stopOnPurpose, height: touchHeight)
        .help(name)
        .accessibilityLabel(name)
    }

    /// Stops the work, but not on the second click of a double click on the
    /// icon that started it: the spinner is then under the pointer.
    private func stopOnPurpose() {
        guard Date().timeIntervalSince(shownAt) > NSEvent.doubleClickInterval else {
            return
        }
        stop()
    }
}

/// The place of an `UpgradeSpinner` in its row or button, when the panel can
/// stop the upgrade.
private struct UpgradeStopKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// Lays the `StopSpinner` of a running upgrade over its row or its button, in
/// the room that the `UpgradeSpinner` leaves: the label of a button gives no
/// click to a button inside it.
private struct UpgradeStop: ViewModifier {
    @Environment(AppStore.self) private var store
    @AppStorage(PrefKey.showsTouchTargets) private var showsTouchTargets: Bool?

    func body(content: Content) -> some View {
        content.overlayPreferenceValue(UpgradeStopKey.self) { place in
            if let place {
                GeometryReader { control in
                    // Under a pointer, a row is lower than a touch area, which
                    // would take the clicks of the rows around it.
                    let touches = PanelInput.shared.drawsForTouch(showsTouchTargets: showsTouchTargets)
                    StopSpinner(
                        name: "Stop the upgrade",
                        touchHeight: touches ? TouchTarget.side : control.size.height,
                        stop: store.cancelActiveJob
                    )
                    .position(x: control[place].midX, y: control[place].midY)
                }
            }
        }
    }
}

/// The search field of the panel: an `NSSearchField`, since SwiftUI draws none
/// outside a toolbar.
///
/// Each key press updates `text`, and so do the clear button and the Escape
/// key, which empty the field.
struct SearchField: NSViewRepresentable {
    @Binding var text: String
    let prompt: String

    /// Width the field asks for, narrow enough to never widen the panel. The
    /// field then fills the room that the panel gives it.
    static let idealWidth: CGFloat = 160

    /// Height of the field: the height of a search field of the regular size,
    /// which the icon of the app beside it takes too.
    static let height = NSSearchField().intrinsicContentSize.height

    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = prompt
        // One action per key press, rather than after a pause in the typing.
        field.sendsSearchStringImmediately = true
        field.target = context.coordinator
        field.action = #selector(Coordinator.textChanged(_:))
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.text = $text
        if field.stringValue != text {
            field.stringValue = text
        }
        field.isEnabled = context.environment.isEnabled
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView field: NSSearchField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? Self.idealWidth, height: Self.height)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    final class Coordinator: NSObject {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        @objc func textChanged(_ field: NSSearchField) {
            text.wrappedValue = field.stringValue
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

/// The chevron of a part of the panel that folds: a section of the list, or the
/// log of an upgrade. It centers in a column of `width`, and VoiceOver reads the
/// state of the part from it.
struct FoldChevron: View {
    @Environment(\.displayScale) private var displayScale

    let expanded: Bool
    let width: CGFloat

    var body: some View {
        Image(systemName: expanded ? "chevron.down" : "chevron.right")
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            // On a Retina screen, `chevron.right` draws one pixel right of the
            // middle of its box.
            .offset(x: expanded || displayScale < 2 ? 0 : -0.5)
            .frame(width: width)
            .accessibilityLabel(expanded ? "Expanded" : "Collapsed")
    }
}

/// The label of a package row: its line, then the upgrade icon in the icon
/// column, or the spinner while its upgrade runs. The update row of the app
/// takes this label too, so the two rows read alike.
struct PackageRowLabel: View {
    let line: AttributedString
    var upgrading = false
    /// Whether a click on the spinner stops the upgrade: see `UpgradeSpinner`.
    var stops = false

    /// Width of the icon column, at the right edge of the whole panel: the icon
    /// of each control, or the spinner in its place, centers in it.
    static let iconWidth: CGFloat = 16

    var body: some View {
        HStack(spacing: 8) {
            Text(line)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            if upgrading {
                UpgradeSpinner(stops: stops)
            } else {
                Image(systemName: "arrow.up.circle")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(width: Self.iconWidth)
                    // VoiceOver reads the versions, then what a click does.
                    .accessibilityLabel("Upgrade")
            }
        }
    }
}

/// The icon of an upgrade of many packages, as wide as the circle of a package
/// row: at the same font size, SF Symbols draws the square a tenth narrower
/// than the circle. VoiceOver skips it: the text beside it says the same.
struct UpgradeAllIcon: View {
    var body: some View {
        Image(systemName: "arrow.up.square.fill")
            .font(.system(size: 14.4))
            .frame(width: PackageRowLabel.iconWidth)
            .accessibilityHidden(true)
    }
}

/// The mark of an error of a manager or of an upgrade, and of a call of mpm
/// that failed: the triangle of `MenuBarSymbol.error`. The white mark of the
/// multicolor symbol reads at 1.5:1 at best on its yellow.
struct ErrorTriangle: View {
    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .symbolRenderingMode(.palette)
            .foregroundStyle(.black, .yellow)
    }
}

/// The spinner that takes the place of an upgrade icon while that upgrade
/// runs. Its frame is no taller than a line of the table, so the row keeps its
/// height.
struct UpgradeSpinner: View {
    /// Whether the panel can stop the upgrade: the place then stays empty, for
    /// the spinner that `UpgradeStop` lays over it.
    let stops: Bool

    var body: some View {
        ProgressView()
            .controlSize(.small)
            .opacity(stops ? 0 : 1)
            .frame(width: PackageRowLabel.iconWidth, height: OutdatedList.monospacedLineHeight)
            .help("Upgrading…")
            .anchorPreference(key: UpgradeStopKey.self, value: .bounds) { stops ? $0 : nil }
    }
}

/// The columns of the aligned table of the list, for the rows outside it: see
/// `PanelView.columns`.
struct ColumnWidthsKey: PreferenceKey {
    static let defaultValue: ColumnWidths? = nil

    static func reduce(value: inout ColumnWidths?, nextValue: () -> ColumnWidths?) {
        value = value ?? nextValue()
    }
}

/// The update row of the app: a band across the panel, in the accent color,
/// that darkens under the pointer. The highlight of `MenuRowButtonStyle`
/// would draw a box of the same color inside the band.
struct BandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Band(configuration: configuration)
    }

    private struct Band: View {
        let configuration: ButtonStyleConfiguration
        @AppStorage(PrefKey.showsTouchTargets) private var showsTouchTargets: Bool?
        @State private var isHovered = false

        /// The space above and below the label.
        private static let padding: CGFloat = 6

        var body: some View {
            // The height of a row of the list: see `PanelInput`.
            let height = PanelInput.shared.rowHeight(showsTouchTargets: showsTouchTargets)
            configuration.label
                .frame(maxWidth: .infinity, minHeight: height.map { $0 - 2 * Self.padding }, alignment: .leading)
                // The insets of the rows of the list, so the two align.
                .padding(.horizontal, OutdatedList.margin + OutdatedList.inset)
                .padding(.vertical, Self.padding)
                // The accent color: yellow marks the errors of a manager,
                // and green the outcome of an upgrade.
                .background(.tint.opacity(isHovered || configuration.isPressed ? 0.24 : 0.12))
                .contentShape(Rectangle())
                .onHover { isHovered = $0 }
        }
    }
}

/// How the panel opened: from a click of the pointer on its icon, or in another
/// way, like a tap of a finger. A finger gets taller rows, as a menu of macOS
/// opened by a finger does, so each row takes taps in an area of the height of
/// a tap target of the Human Interface Guidelines.
///
/// On macOS 27, `MenuBarAgent`, a process of the system, takes a tap on the
/// icon and sends the action that opens the panel. No event of the tap reaches
/// mpm: a monitor of the events of a touch, local or global, sees a tap in a
/// window of mpm, but never a tap on the icon. A click on the icon sends a
/// click of the mouse to mpm or to another app a fraction of a second before
/// the panel opens, and a tap sends none. So, when mpm saw no click of the
/// mouse in the `clickLimit` seconds before an opening, the panel takes the
/// opening for a tap. A click anywhere else in that time makes the panel take a
/// tap for a click.
///
/// Each opening logs what the panel saw, so that a log tells a tap from a
/// click. The rows keep their height until the panel closes, so that no row
/// moves under the pointer or the finger.
@MainActor
@Observable
final class PanelInput {
    static let shared = PanelInput()

    /// Whether the panel opened in another way than a click of the pointer.
    fileprivate(set) var isTouch = false

    /// The latest click of the mouse that mpm saw: when, and where on the screen.
    private(set) var lastClick: (time: Date, location: CGPoint)?

    /// How long before an opening of the panel a click still tells that the
    /// pointer opened it. A click opens the panel in a fraction of a second: the
    /// limit leaves room for a main thread that is busy.
    static let clickLimit: TimeInterval = 1

    /// Whether a click of the mouse opened the panel: mpm saw one in the
    /// `clickLimit` seconds before, or less.
    var openedByClick: Bool {
        lastClick.map { Date().timeIntervalSince($0.time) <= Self.clickLimit } ?? false
    }

    /// Starts to record the clicks of the mouse: in the windows of mpm, and in
    /// the windows of the other apps. Call it once, at launch.
    func watchClicks() {
        NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { event in
            // `locationInWindow` is a place on the screen only for an event
            // of another app, which has no window here.
            MainActor.assumeIsolated {
                PanelInput.shared.lastClick = (Date(), NSEvent.mouseLocation)
            }
            return event
        }
        NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { event in
            DispatchQueue.main.async {
                PanelInput.shared.lastClick = (Date(), event.locationInWindow)
            }
        }
    }

    /// The smallest height of a row that takes taps, in points: the side of a
    /// tap target when the panel draws for a finger, and nil otherwise.
    ///
    /// The panel sets `isTouch` once it is on screen, so a row reads this in
    /// its body: the change then draws the row again, at the new height.
    func rowHeight(showsTouchTargets: Bool?) -> CGFloat? {
        drawsForTouch(showsTouchTargets: showsTouchTargets) ? TouchTarget.side : nil
    }

    /// Whether the panel draws what a finger needs: when a finger opened it, or
    /// as the `showsTouchTargets` user default says, once set.
    func drawsForTouch(showsTouchTargets: Bool?) -> Bool {
        showsTouchTargets ?? isTouch
    }
}

/// A full-width row that highlights under the pointer, like a menu item. The
/// highlight is a light tint, so the colors of a version diff stay readable.
/// It grows to the height of a tap target when a finger opened the panel: see
/// `PanelInput`.
struct MenuRowButtonStyle: ButtonStyle {
    /// Space between the label and the right end of the highlight.
    let trailingInset: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, trailingInset: trailingInset)
    }

    private struct Row: View {
        let configuration: ButtonStyleConfiguration
        let trailingInset: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @AppStorage(PrefKey.showsTouchTargets) private var showsTouchTargets: Bool?
        @State private var isHovered = false

        /// The space above and below the label.
        private static let padding: CGFloat = 2

        var body: some View {
            let highlighted = isEnabled && (isHovered || configuration.isPressed)
            let height = PanelInput.shared.rowHeight(showsTouchTargets: showsTouchTargets)
            configuration.label
                .frame(maxWidth: .infinity, minHeight: height.map { $0 - 2 * Self.padding }, alignment: .leading)
                .padding(.leading, OutdatedList.inset)
                .padding(.trailing, trailingInset)
                .padding(.vertical, Self.padding)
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

/// The height of a row of the list, for a line without the button style of
/// these rows, like the header of a section that does not fold. When a finger
/// opens the panel, the line grows as the rows do: see `PanelInput`.
///
/// A text that wraps, like an error, keeps above its first line and below its
/// last the space that a row keeps around its line.
struct RowHeight: ViewModifier {
    /// The height of one line of a text that wraps. Nil for a line that never
    /// wraps, which takes the height of a row.
    var lineHeight: CGFloat?
    @AppStorage(PrefKey.showsTouchTargets) private var showsTouchTargets: Bool?

    func body(content: Content) -> some View {
        let height = PanelInput.shared.rowHeight(showsTouchTargets: showsTouchTargets)
        content
            .padding(.vertical, space(in: height))
            .frame(minHeight: lineHeight == nil ? height : nil)
    }

    /// The space above and below a text that wraps, in a row of `height`.
    private func space(in height: CGFloat?) -> CGFloat {
        guard let height, let lineHeight else {
            return 0
        }
        return max(0, height - lineHeight) / 2
    }
}

/// The items of the context menu of an upgrade: the two places to run it, and
/// a copy of its command. A touchscreen opens this menu with a touch and hold,
/// in place of the Option key and the tooltip.
struct UpgradeMenu: View {
    /// The command line that the upgrade runs, or `nil` when the Settings
    /// block every manager: the menu then says so in the place of the copy.
    let command: String?
    /// Both full versions of a package, when its row cut some characters.
    var versions: String?
    /// Whether the upgrade cannot start now.
    let blocked: Bool
    /// Starts the upgrade, in a terminal when given `true`.
    let upgrade: (Bool) -> Void

    var body: some View {
        if let versions {
            Text(versions)
            Divider()
        }
        Button("Upgrade in the Panel") {
            upgrade(false)
        }
        .disabled(blocked)
        Button("Upgrade in a Terminal") {
            upgrade(true)
        }
        .disabled(blocked)
        Divider()
        if let command {
            Button("Copy Command") {
                Pasteboard.copy(command)
            }
        } else {
            Text(AppStore.noManagerMessage)
        }
    }
}

/// The tooltip of an upgrade: its command line, then where an Option-click runs
/// it, which is the place that a plain click does not take.
enum UpgradeTooltip {
    /// - Parameter upgradeInTerminal: Whether a plain click runs an upgrade in a
    ///   terminal, as the Settings say.
    static func text(_ command: String, upgradeInTerminal: Bool) -> String {
        ShellPrompt.line(command) + "\n"
            + (upgradeInTerminal ? "⌥ + Click to run in the panel" : "⌥ + Click to run in a terminal")
    }
}

/// The general pasteboard.
enum Pasteboard {
    /// Puts `text` on the pasteboard, in place of what it holds.
    @MainActor
    static func copy(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    /// Copies `text`, and adds one to `copies` for a moment. A view shows the sign
    /// of a copy while `copies` is not zero, so the sign of a second copy also
    /// lasts that moment.
    @MainActor
    static func copy(_ text: String, counting copies: Binding<Int>) {
        copy(text)
        copies.wrappedValue += 1
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            copies.wrappedValue -= 1
        }
    }
}

/// The touch area of a small control: at least `side` points on each side,
/// centered on the control, which keeps its size. On a Mac with a
/// touchscreen, the Human Interface Guidelines ask for bigger tap targets, not
/// bigger controls.
///
/// A clear view behind the control takes the taps that land around it, and
/// runs the action of the control. A larger `contentShape` would not do: on
/// the button or on its label, it takes no tap past the bounds of the button,
/// in any button style. A tap on the control itself still reaches the
/// control, with its pressed look. Apply it before `.disabled`, which then
/// turns off both.
///
/// The area reaches past the control by half of what it lacks of `side`,
/// about 10 points around a symbol: no other control sits in that margin.
/// Two small controls side by side keep `spacing` between them.
struct TouchTarget: ViewModifier {
    /// The smallest side of a tap target of the guidelines, in points.
    static let side: CGFloat = 36

    /// Space between two small controls side by side, in points: the touch
    /// area of neither covers the other control.
    static let spacing: CGFloat = 20

    let action: () -> Void
    /// The height of the area. In a row that is lower than `side`, the area
    /// takes the height of the row, or it would cover the rows around it.
    var height = Self.side
    @AppStorage(PrefKey.showsTouchTargets) private var shows = false

    func body(content: Content) -> some View {
        content
            .background {
                Color.clear
                    .frame(minWidth: Self.side, minHeight: height)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: action)
            }
            .overlay {
                if shows {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.accentColor.opacity(0.15))
                        .strokeBorder(Color.accentColor.opacity(0.8))
                        .frame(minWidth: Self.side, minHeight: height)
                        .allowsHitTesting(false)
                }
            }
    }
}

extension View {
    /// Fills the width of the panel, and wraps at `PanelView.wrappingWidth`
    /// rather than widen it: for a text that can be long.
    func wrapsInPanel() -> some View {
        frame(idealWidth: PanelView.wrappingWidth, maxWidth: .infinity, alignment: .leading)
    }

    /// Gives a small control the touch area of the guidelines: see
    /// `TouchTarget`.
    func touchTarget(perform action: @escaping () -> Void, height: CGFloat = TouchTarget.side) -> some View {
        modifier(TouchTarget(action: action, height: height))
    }
}
