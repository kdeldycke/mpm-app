import AppKit
import MPMKit
import SwiftUI

/// Inline console for the active upgrade job, with the underlying command
/// always visible.
///
/// While the job runs, it shows the last line of progress mpm wrote. Once it
/// ends, it renders the report mpm printed as JSON: one row per package, with
/// its outcome. The raw output stays one click away, and opens by itself when
/// no report could be read.
struct ConsoleView: View {
    @Environment(AppStore.self) private var store

    let job: UpgradeJob

    @State private var showsLog = false
    /// Shows *Copied* after the command line for a moment after a copy.
    @State private var copiedCommand = false
    /// Shows a checkmark on the copy button for a moment after a copy.
    @State private var copied = false
    /// The widths of the log and of its text, which differ by the strip of a
    /// scroller of the legacy style.
    @State private var logWidth: CGFloat = 0
    @State private var textWidth: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                statusIndicator
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if job.isRunning {
                    Button(action: stop) {
                        Image(systemName: "stop.circle")
                    }
                    .buttonStyle(.borderless)
                    .touchTarget(perform: stop)
                    .help("Stop the upgrade")
                } else {
                    Button(action: close) {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .touchTarget(perform: close)
                    .help("Close")
                }
            }
            commandLine
            if job.isRunning {
                // The spinner of the title says the job runs.
                Text(job.progressLine ?? "Starting…")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            } else if let report = job.report {
                ChangeReportView(report: report)
            }
            if !job.isRunning, !job.succeeded, let detail = job.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.readableRed)
                    .textSelection(.enabled)
            }
            DisclosureGroup(isExpanded: logExpanded) {
                log
            } label: {
                // A click anywhere on the row opens and closes the log, not
                // only a click on the chevron.
                Text("Log")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        withAnimation {
                            logExpanded.wrappedValue.toggle()
                        }
                    }
            }
            .font(.caption)
        }
        .padding(10)
        .background(Self.background)
    }

    /// Like a terminal: black in a dark panel, where a shade blends into the
    /// panel, and a darker shade of a light panel, like a code block. The
    /// shade is translucent, as the panel is: over a dark window, an opaque
    /// gray stays light while the panel goes dark, and the package list then
    /// looks dimmed beside it.
    static let background = Color(
        nsColor: NSColor(name: nil) { appearance in
            appearance.isDark ? .black : NSColor(white: 0, alpha: 0.05)
        })

    private func stop() {
        store.cancelActiveJob()
    }

    private func close() {
        store.dismissJob()
    }

    /// Open on demand, or by itself once the job ended with no report to show.
    private var logExpanded: Binding<Bool> {
        Binding(
            get: { showsLog || (!job.isRunning && job.report == nil) },
            set: { showsLog = $0 }
        )
    }

    private var log: some View {
        ScrollViewReader { proxy in
            FitHeightLayout(maxHeight: 140) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(job.lines) { line in
                            Text(line.text.isEmpty ? " " : line.text)
                                .font(.caption.monospaced())
                                .foregroundStyle(line.isStderr ? Color.secondary : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                        }
                    }
                    .padding(6)
                    // The text never runs under the copy button.
                    .padding(.trailing, copyButtonMargin)
                    .textSelection(.enabled)
                    .onGeometryChange(for: CGFloat.self) { geometry in
                        geometry.size.width
                    } action: { width in
                        textWidth = width
                    }
                }
            }
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.width
            } action: { width in
                logWidth = width
            }
            // In the top right corner, left of the scroller, which keeps the
            // right edge of the log.
            .overlay(alignment: .topTrailing) {
                copyButton
                    .padding(.top, Self.copyButtonInset)
                    .padding(.trailing, Self.scrollerWidth + Self.copyButtonInset)
            }
            // A shade apart from the console, in either appearance.
            .background(Color.primary.opacity(0.05))
            .onChange(of: job.lines.count) {
                if let lastID = job.lines.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    /// The width of a scroller, in the style that the user picks in System
    /// Settings.
    private static var scrollerWidth: CGFloat {
        NSScroller.scrollerWidth(for: .regular, scrollerStyle: NSScroller.preferredScrollerStyle)
    }

    /// The room at the right of the text for the copy button and the scroller.
    /// A scroller of the legacy style takes a strip of the log, which the text
    /// then lacks. A scroller of the overlay style draws over the text.
    private var copyButtonMargin: CGFloat {
        let scrollerStrip = max(0, logWidth - textWidth)
        return Self.copyButtonSide + Self.copyButtonInset + max(0, Self.scrollerWidth - scrollerStrip)
    }

    /// The side of the copy button: its icon, and the padding around it.
    private static let copyIconSide: CGFloat = 14
    private static let copyIconPadding: CGFloat = 5
    private static let copyButtonSide = copyIconSide + 2 * copyIconPadding

    /// The space between the copy button and the top of the log, and between
    /// the button and the scroller: as much as around the text. The touch area
    /// of the button then stays off the scroller.
    private static let copyButtonInset: CGFloat = 6

    /// Copies the whole log, from the top right corner of the log, like the
    /// copy button Sphinx puts on a code block.
    private var copyButton: some View {
        Button(action: copyLog) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .frame(width: Self.copyIconSide, height: Self.copyIconSide)
                .padding(Self.copyIconPadding)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(copied ? Color.readableGreen : Color.secondary)
        .touchTarget(perform: copyLog)
        .help(copied ? "Copied" : "Copy the log")
        .disabled(job.lines.isEmpty)
    }

    private func copyLog() {
        Pasteboard.copy(job.fullText)
        showForAMoment($copied)
    }

    /// The command of the job behind a `$` prompt, as a line to paste into a
    /// terminal. A double click copies the command without the prompt: a text
    /// selection would take one word at a double click, and the prompt too.
    /// The context menu copies it too, for a touchscreen, which shows no
    /// tooltip to tell about the double click.
    private var commandLine: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: ShellPrompt.text)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
            Text(job.command)
                .foregroundStyle(.secondary)
                .onTapGesture(count: 2, perform: copyCommand)
                .help("Double-click to copy the command.")
                .contextMenu {
                    Button("Copy Command", action: copyCommand)
                }
            if copiedCommand {
                // The gray of the command: the tertiary gray of the prompt
                // reads at 2:1 at best.
                Text("  Copied")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.caption.monospaced())
    }

    private func copyCommand() {
        Pasteboard.copy(job.command)
        showForAMoment($copiedCommand)
    }

    /// Shows the sign of a copy for a moment: turns on `shown`, then turns it
    /// off 1.5 seconds later.
    private func showForAMoment(_ shown: Binding<Bool>) {
        shown.wrappedValue = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            shown.wrappedValue = false
        }
    }

    /// The spinner of a package row while the job runs, then a green or a red
    /// dot.
    @ViewBuilder
    private var statusIndicator: some View {
        if job.isRunning {
            UpgradeSpinner()
        } else {
            Circle()
                .fill(job.succeeded ? Color.readableGreen : Color.readableRed)
                .frame(width: 8, height: 8)
        }
    }
}

/// Takes the width it is offered, and the height of its content up to a
/// maximum. A scroll view is as tall as it is offered, so a short log would
/// otherwise leave blank space under its lines.
struct FitHeightLayout: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let child = subviews.first else {
            return .zero
        }
        let width = proposal.width ?? child.sizeThatFits(.unspecified).width
        let height = child.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
        return CGSize(width: width, height: min(height, maxHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

/// The packages an upgrade touched, each with its versions and its outcome,
/// then the errors the managers reported.
///
/// A row reads like the row of an outdated package in the list: the name, then
/// the versions around the arrow in the same colors, in the same font, and
/// aligned the same way in a table. The outcome takes the place of the upgrade
/// icon.
struct ChangeReportView: View {
    @AppStorage(PrefKey.tableRendering) private var tableRendering = true

    let report: ChangeReport

    var body: some View {
        let columns = tableRendering ? ColumnWidths(Self.packages(report)) : nil
        VStack(alignment: .leading, spacing: OutdatedList.spacing) {
            if report.changes.isEmpty, report.errors.isEmpty {
                Label("Nothing changed.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
            ForEach(report.changes) { change in
                let outcome = Outcome(change.status)
                HStack(spacing: 8) {
                    Text(Self.line(change, columns: columns))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(outcome.label)
                        .font(.caption)
                        .foregroundStyle(outcome.color)
                    Image(systemName: outcome.symbol)
                        .font(.body)
                        .foregroundStyle(outcome.color)
                }
                .padding(.vertical, 2)
                .help("\(change.managerID): \(change.packageID)")
            }
            ForEach(report.errors, id: \.self) { error in
                Text(error)
                    .font(.caption.monospaced())
                    .foregroundStyle(Color.readableRed)
                    .textSelection(.enabled)
            }
        }
        .font(tableRendering ? OutdatedList.monospaced : .body)
    }

    /// The changes as outdated packages, for the widths of the table columns.
    private static func packages(_ report: ChangeReport) -> [OutdatedPackage] {
        report.changes.map {
            OutdatedPackage(
                id: $0.packageID, name: $0.name, installedVersion: $0.fromVersion, latestVersion: $0.toVersion ?? ""
            )
        }
    }

    /// The name, then both versions with the colors of the list, or the one
    /// version of an installed or a removed package.
    private static func line(_ change: ChangeReport.Change, columns: ColumnWidths?) -> AttributedString {
        guard let from = change.fromVersion, let to = change.toVersion, from != to else {
            var version = AttributedString(change.toVersion ?? change.fromVersion ?? "")
            version.swiftUI.foregroundColor = .secondary
            return AttributedString(change.displayName + "  ") + version
        }
        let versions = VersionPair(
            OutdatedPackage(id: change.packageID, name: change.name, installedVersion: from, latestVersion: to)
        )
        return columns.map { versions.alignedLine(name: change.displayName, columns: $0) }
            ?? versions.line(name: change.displayName)
    }

    /// How a row shows one outcome word of mpm.
    private struct Outcome {
        let symbol: String
        let color: Color
        let label: String

        init(_ status: String) {
            switch status {
            case "upgraded":
                // An up arrow marks a click that installs a new version, never
                // an outcome: see AGENTS.md.
                (symbol, color, label) = ("checkmark.circle.fill", .readableGreen, "Upgraded")
            case "downgraded":
                (symbol, color, label) = ("arrow.down.circle.fill", .readableOrange, "Downgraded")
            case "installed":
                (symbol, color, label) = ("plus.circle.fill", .readableTeal, "Installed")
            case "removed":
                (symbol, color, label) = ("minus.circle.fill", .secondary, "Removed")
            case "cooldown":
                (symbol, color, label) = ("clock.fill", .readableOrange, "Held by the cooldown")
            case "still outdated":
                (symbol, color, label) = ("exclamationmark.circle.fill", .readableRed, "Still outdated")
            default:
                // An outcome a later mpm adds, shown in its own words.
                (symbol, color, label) = ("questionmark.circle", .secondary, status)
            }
        }
    }
}
