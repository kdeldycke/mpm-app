import AppKit
import SwiftUI

/// Inline console for the active upgrade job: streamed output, stderr tinted,
/// auto-scroll, copyable, with the underlying command always visible.
struct ConsoleView: View {
    @Environment(AppStore.self) private var store

    let job: UpgradeJob

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                statusDot
                Text(job.title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button("Copy") {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    pasteboard.setString(job.fullText, forType: .string)
                }
                .controlSize(.small)
                .disabled(job.lines.isEmpty)
                if job.isRunning {
                    Button("Stop") {
                        store.cancelActiveJob()
                    }
                    .controlSize(.small)
                } else {
                    Button("Close") {
                        store.dismissJob()
                    }
                    .controlSize(.small)
                }
            }
            Text(job.command)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(job.lines) { line in
                            Text(line.text.isEmpty ? " " : line.text)
                                .font(.caption.monospaced())
                                .foregroundStyle(line.isStderr ? Color.red : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                        }
                    }
                    .padding(6)
                    .textSelection(.enabled)
                }
                .frame(height: 160)
                .background(Color(nsColor: .textBackgroundColor))
                .onChange(of: job.lines.count) {
                    if let lastID = job.lines.last?.id {
                        proxy.scrollTo(lastID, anchor: .bottom)
                    }
                }
            }
            if !job.isRunning, !job.succeeded, let detail = job.detail {
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .padding(10)
    }

    private var statusDot: some View {
        Circle()
            .fill(job.isRunning ? Color.orange : (job.succeeded ? Color.green : Color.red))
            .frame(width: 8, height: 8)
    }
}
