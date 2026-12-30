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
    private static let spacing: CGFloat = 6

    /// Diameter of the dot before the title. Each mark at the left edge of the
    /// console centers in the same width: the `$` of the command, the marks of
    /// the outcomes and of the errors, and the chevron of the log.
    static let markWidth: CGFloat = 8

    /// Space between a mark and the text after it.
    static let markSpacing: CGFloat = 6

    /// Where the text column starts, from the padding of the console. A text
    /// with no mark, like the line of progress, starts there too.
    static let textInset = markWidth + markSpacing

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
        VStack(alignment: .leading, spacing: Self.spacing) {
            HStack(spacing: Self.markSpacing) {
                statusMark
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if job.isRunning {
                    Button(action: stop) {
                        Image(systemName: "stop.circle")
                            .frame(width: PackageRowLabel.iconWidth)
                    }
                    .buttonStyle(.borderless)
                    .touchTarget(perform: stop)
                    .help("Stop the upgrade")
                    .accessibilityLabel("Stop the upgrade")
                } else {
                    Button(action: close) {
                        Image(systemName: "xmark.circle")
                            .frame(width: PackageRowLabel.iconWidth)
                    }
                    .buttonStyle(.borderless)
                    .touchTarget(perform: close)
                    .help("Close")
                    .accessibilityLabel("Close")
                }
            }
            .padding(.trailing, iconInset)
            .wrapsInPanel()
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
                log
                    .wrapsInPanel()
            }
        }
        .padding(OutdatedList.margin)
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

    private func stop() {
        store.cancelActiveJob()
    }

    private func close() {
        store.dismissJob()
    }

    /// Open on demand, or by itself once the job ended with an output but no
    /// report to show.
    private var logExpanded: Bool {
        showsLog || (!job.isRunning && job.report == nil && !job.lines.isEmpty)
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
        .accessibilityLabel(copied ? "Copied" : "Copy the log")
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
        HStack(alignment: .firstTextBaseline, spacing: Self.markSpacing) {
            Text(verbatim: ShellPrompt.symbol)
                .foregroundStyle(.tertiary)
                .inMarkColumn()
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
                Text(" Copied")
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
    /// Centers a mark in the column at the left edge of the console. VoiceOver
    /// skips it: the text after it says the same.
    fileprivate func inMarkColumn() -> some View {
        frame(width: ConsoleView.markWidth)
            .accessibilityHidden(true)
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
        let versions = VersionPair(change)
        let line =
            columns.map { versions.alignedLine(name: change.displayName, columns: $0, indent: Self.indent) }
            ?? versions.line(name: change.displayName)
        return HStack(spacing: ConsoleView.markSpacing) {
            mark(outcome.symbol)
                .foregroundStyle(outcome.color)
            Text(line)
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
