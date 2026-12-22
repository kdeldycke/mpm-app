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
    /// Shows a checkmark on the copy button for a moment after a copy.
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                statusDot
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                if job.isRunning {
                    Button {
                        store.cancelActiveJob()
                    } label: {
                        Image(systemName: "stop.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Stop the upgrade")
                } else {
                    Button {
                        store.dismissJob()
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Close")
                }
            }
            Text(job.command)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            if job.isRunning {
                HStack(spacing: 6) {
                    ProgressView()
                        .controlSize(.small)
                    Text(job.progressLine ?? "Starting…")
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            } else if let report = job.report {
                ChangeReportView(report: report)
            }
            if !job.isRunning, !job.succeeded, let detail = job.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            DisclosureGroup("Log", isExpanded: logExpanded) {
                log
            }
            .font(.caption)
        }
        .padding(10)
        // Like a terminal, in both appearances. The dark scheme keeps the
        // secondary text, the report and the errors readable on it.
        .background(Self.background)
        .environment(\.colorScheme, .dark)
    }

    /// The black of a terminal, opaque so the console looks the same in the
    /// light and the dark panel. A lighter shade blends into the dark panel.
    static let background = Color.black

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
                    .textSelection(.enabled)
                }
            }
            // A shade lighter than the console, whatever the appearance.
            .background(Color.white.opacity(0.06))
            .overlay(alignment: .topTrailing) {
                copyButton
            }
            .onChange(of: job.lines.count) {
                if let lastID = job.lines.last?.id {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
    }

    /// Copies the whole log, from the top right corner of the log, like the
    /// copy button Sphinx puts on a code block.
    private var copyButton: some View {
        Button {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(job.fullText, forType: .string)
            copied = true
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1.5))
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .frame(width: 14, height: 14)
                .padding(5)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 5))
        }
        .buttonStyle(.plain)
        .foregroundStyle(copied ? Color.green : Color.secondary)
        .help(copied ? "Copied" : "Copy the log")
        .disabled(job.lines.isEmpty)
        // Clear of the scroller, on the right edge.
        .padding(.top, 6)
        .padding(.trailing, 16)
    }

    private var statusDot: some View {
        Circle()
            .fill(job.isRunning ? Color.orange : (job.succeeded ? Color.green : Color.red))
            .frame(width: 8, height: 8)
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
struct ChangeReportView: View {
    let report: ChangeReport

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if report.changes.isEmpty, report.errors.isEmpty {
                Label("Nothing changed.", systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
            ForEach(report.changes) { change in
                let outcome = Outcome(change.status)
                HStack(spacing: 6) {
                    Image(systemName: outcome.symbol)
                        .foregroundStyle(outcome.color)
                    Text(change.displayName)
                        .fontWeight(.medium)
                    Text(Self.versions(change))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 8)
                    Text(outcome.label)
                        .font(.caption)
                        .foregroundStyle(outcome.color)
                }
                .help("\(change.managerID): \(change.packageID)")
            }
            ForEach(report.errors, id: \.self) { error in
                Text(error)
                    .font(.caption.monospaced())
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .font(.callout)
    }

    private static func versions(_ change: ChangeReport.Change) -> String {
        switch (change.fromVersion, change.toVersion) {
        case let (from?, to?) where from != to:
            return "\(from) → \(to)"
        case let (_, to?):
            return to
        case let (from?, nil):
            return from
        default:
            return ""
        }
    }

    /// How a row shows one outcome word of mpm.
    private struct Outcome {
        let symbol: String
        let color: Color
        let label: String

        init(_ status: String) {
            switch status {
            case "upgraded":
                (symbol, color, label) = ("arrow.up.circle.fill", .green, "Upgraded")
            case "downgraded":
                (symbol, color, label) = ("arrow.down.circle.fill", .orange, "Downgraded")
            case "installed":
                (symbol, color, label) = ("plus.circle.fill", .blue, "Installed")
            case "removed":
                (symbol, color, label) = ("minus.circle.fill", .secondary, "Removed")
            case "cooldown":
                (symbol, color, label) = ("clock.fill", .orange, "Held by the cooldown")
            case "still outdated":
                (symbol, color, label) = ("exclamationmark.circle.fill", .red, "Still outdated")
            default:
                // An outcome a later mpm adds, shown in its own words.
                (symbol, color, label) = ("questionmark.circle", .secondary, status)
            }
        }
    }
}
