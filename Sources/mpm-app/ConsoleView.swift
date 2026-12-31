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
    /// The columns of the aligned table of the panel, when it is on: see
    /// `PanelView.columns`.
    let columns: ColumnWidths?
    /// Space between the padding of the console and the icon column of the
    /// panel, where its stop and close buttons go.
    let iconInset: CGFloat

    /// Space between the rows of the console.
    static let spacing: CGFloat = 6

    /// Diameter of the dot before the title. Each mark at the left edge of the
    /// console centers in the same width: the `$` of the command, the marks of
    /// the outcomes and of the errors, and the chevron of the log.
    static let markWidth: CGFloat = 8

    /// Space between a mark and the text after it.
    static let markSpacing: CGFloat = 6

    /// Where the text column starts, from the padding of the console. A text
    /// with no mark, like the line of progress, starts there too.
    static let textInset = markWidth + markSpacing

    /// Whether the user opened or closed the log. Nil leaves it to `logExpanded`.
    @State private var showsLog: Bool?
    @AppStorage(PrefKey.showsTouchTargets) private var showsTouchTargets: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            HStack(spacing: Self.markSpacing) {
                statusMark
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if job.isRunning {
                    titleButton("stop.circle", name: "Stop the upgrade", action: store.cancelActiveJob)
                } else {
                    titleButton("xmark.circle", name: "Close", action: store.dismissJob)
                }
            }
            .padding(.trailing, iconInset)
            .wrapsInPanel()
            .modifier(RowHeight())
            commandLine
                .wrapsInPanel()
            if job.isRunning {
                // The spinner of the title says the job runs.
                Text(job.progressLine ?? "Starting…")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .padding(.leading, Self.textInset)
                    .wrapsInPanel()
            } else {
                if let report = job.report {
                    ChangeReportView(report: report, columns: columns, iconInset: iconInset)
                }
                failures
            }
            logRow
            if logExpanded {
                CommandLogView(lines: job.lines, iconInset: iconInset) {
                    job.transcript
                }
                .padding(.leading, Self.textInset)
                .wrapsInPanel()
            }
        }
        .padding(OutdatedList.margin)
        .background(Self.background)
        // A log closed during the upgrade still opens by itself at its end.
        .onChange(of: job.isRunning) {
            if showsLog == false {
                showsLog = nil
            }
        }
    }

    /// Like a terminal: black in a dark panel, where a shade blends into the
    /// panel, and a darker shade of a light panel, like a code block. The
    /// shade is translucent, as the panel is: over a dark window, an opaque
    /// gray stays light while the panel goes dark, and the package list then
    /// looks dimmed beside it.
    static let background = Color.adaptive(light: NSColor(white: 0, alpha: 0.05), dark: .black)

    /// What went wrong: the errors that the managers reported, then why the
    /// job failed. This is about the whole upgrade: more space above it than
    /// between two packages sets it apart from the last one.
    @ViewBuilder
    private var failures: some View {
        let errors = job.report?.errors ?? []
        let detail = job.succeeded ? nil : job.detail
        if !errors.isEmpty || detail != nil {
            VStack(alignment: .leading, spacing: Self.spacing) {
                ForEach(errors, id: \.self) { error in
                    HStack(alignment: .firstTextBaseline, spacing: Self.markSpacing) {
                        ErrorTriangle()
                            .font(.caption)
                            .inMarkColumn()
                        Text(error)
                            .font(.caption.monospaced())
                    }
                }
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .padding(.leading, Self.textInset)
                }
            }
            .foregroundStyle(Color.readableRed)
            .textSelection(.enabled)
            .padding(.top, job.report?.changes.isEmpty == false ? Self.spacing : 0)
            .wrapsInPanel()
        }
    }

    /// A button at the end of the title, in the icon column of the panel.
    private func titleButton(_ symbol: String, name: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: PackageRowLabel.iconWidth)
        }
        .buttonStyle(.borderless)
        .touchTarget(perform: action)
        .help(name)
        .accessibilityLabel(name)
    }

    /// Open on demand, or by itself once the job ended with an output but no
    /// report to show.
    private var logExpanded: Bool {
        showsLog ?? (!job.isRunning && job.report == nil && !job.lines.isEmpty)
    }

    private func toggleLog() {
        withAnimation {
            showsLog = !logExpanded
        }
    }

    /// The row that opens and closes the log. Its chevron is the one of a
    /// section of the list: the one of a `DisclosureGroup` leaves the line of
    /// the marks when it opens. A finger gets a taller row, like in the list: a
    /// wider touch area would cover the error above.
    private var logRow: some View {
        Button(action: toggleLog) {
            HStack(spacing: Self.markSpacing) {
                FoldChevron(expanded: logExpanded, width: Self.markWidth)
                Text("Log")
                    .font(.caption)
                Spacer(minLength: 0)
            }
            .modifier(RowHeight())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// The command of the job. For a finger, its row grows like the one of the
    /// log, and so does the touch area of its copy button. A pointer keeps the
    /// row low: a taller area would cover the button above.
    private var commandLine: some View {
        let height = PanelInput.shared.rowHeight(showsTouchTargets: showsTouchTargets)
        return CommandLineView(
            command: job.command, iconInset: iconInset, touchHeight: height ?? Self.commandTouchHeight
        )
        .modifier(RowHeight(lineHeight: CopyButton.height))
    }

    /// The height of the touch area of the copy button of the command under a
    /// pointer: a line of the command, and the space around it.
    private static let commandTouchHeight = CopyButton.height + 2 * spacing

    /// A spinner while the job runs, then a green or a red dot in its place, so
    /// that the title does not move.
    @ViewBuilder
    private var statusMark: some View {
        if job.isRunning {
            // About as wide as the marks of the outcomes.
            ProgressView()
                .controlSize(.mini)
                .frame(width: Self.markWidth, height: Self.markWidth)
                .help("Upgrading…")
        } else {
            Circle()
                .fill(job.succeeded ? Color.readableGreen : Color.readableRed)
                .frame(width: Self.markWidth, height: Self.markWidth)
        }
    }
}

extension View {
    /// Centers a mark in the column at the left edge of the console, or of an
    /// error in the Settings. VoiceOver skips it: the text after it says the same.
    func inMarkColumn(width: CGFloat = ConsoleView.markWidth) -> some View {
        frame(width: width)
            .accessibilityHidden(true)
    }
}

/// The packages an upgrade touched, each with its versions and its outcome.
///
/// A row reads like the row of an outdated package in the list: the name, then
/// the versions around the arrow in the same colors, in the same font, and in
/// the same columns in a table. The mark of its outcome leads the row, and the
/// label of the outcome ends it: the icon column of the panel holds controls
/// only.
struct ChangeReportView: View {
    let report: ChangeReport
    /// The columns of the aligned table of the panel, when it is on.
    let columns: ColumnWidths?
    /// Space between the right edge of the report and the icon column.
    let iconInset: CGFloat

    /// How much further right than the names of the list the names of the
    /// report start: the marks go before them.
    static let indent = ConsoleView.textInset - OutdatedList.inset

    var body: some View {
        VStack(alignment: .leading, spacing: OutdatedList.spacing) {
            if report.changes.isEmpty, report.errors.isEmpty {
                HStack(spacing: ConsoleView.markSpacing) {
                    mark("checkmark.circle")
                    Text("Nothing changed.")
                }
                .foregroundStyle(.secondary)
            }
            ForEach(report.changes, content: row)
        }
        .font(columns == nil ? .body : OutdatedList.monospaced)
    }

    /// One package. Like a row of the list, it widens the panel rather than cut
    /// its versions: a cut would move its arrow off the line of the others.
    private func row(_ change: ChangeReport.Change) -> some View {
        let outcome = Outcome(change.status)
        return HStack(spacing: ConsoleView.markSpacing) {
            mark(outcome.symbol)
                .foregroundStyle(outcome.color)
            Text(VersionPair(change).row(name: change.displayName, columns: columns, indent: Self.indent))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            Text(outcome.label)
                .font(.caption)
                .foregroundStyle(outcome.color)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.vertical, 2)
        // The labels end where the count badges of the list end.
        .padding(.trailing, iconInset + PackageRowLabel.iconWidth + OutdatedList.headerSpacing)
        .help("\(change.managerID): \(change.packageID)")
    }

    private func mark(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.caption)
            .inMarkColumn()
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
            case "no password":
                (symbol, color, label) = ("lock.circle.fill", .readableRed, "Password needed")
            case "still outdated":
                (symbol, color, label) = ("exclamationmark.circle.fill", .readableRed, "Still outdated")
            default:
                // An outcome a later mpm adds, shown in its own words.
                (symbol, color, label) = ("questionmark.circle", .secondary, status)
            }
        }
    }
}
