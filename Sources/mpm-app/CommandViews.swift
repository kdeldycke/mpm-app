import AppKit
import MPMKit
import SwiftUI

/// The command line of a call of mpm behind its `$` prompt, and a button that
/// copies it.
///
/// A copy leaves out the prompt, so that the text pastes into a terminal. A
/// double click on the command copies it too: a text selection would take one
/// word at a double click, and the prompt too. So does its shortcut menu, for a
/// touchscreen, which shows no tooltip to tell about the double click.
struct CommandLineView: View {
    let command: String
    /// Width of the column of the prompt, under the mark of the title.
    var markWidth = ConsoleView.markWidth
    /// Space between the icon of the button and the right edge.
    let iconInset: CGFloat
    /// Height of the touch area of the button: see `TouchTarget.height`.
    var touchHeight = TouchTarget.side

    /// The copies of the last moment: see `Pasteboard.copy(_:counting:)`.
    @State private var copies = 0

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ConsoleView.markSpacing) {
            Text(verbatim: ShellPrompt.symbol)
                .foregroundStyle(.tertiary)
                .inMarkColumn(width: markWidth)
            Text(ShellPrompt.wrapping(command))
                .foregroundStyle(.secondary)
                .accessibilityLabel(command)
                .onTapGesture(count: 2, perform: copy)
                .help("Double-click to copy the command.")
                .contextMenu {
                    Button("Copy Command", action: copy)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            CopyButton(name: "Copy the command", copied: copies > 0, touchHeight: touchHeight, copy: copy)
        }
        .font(.caption.monospaced())
        .padding(.trailing, iconInset)
    }

    private func copy() {
        Pasteboard.copy(command, counting: $copies)
    }
}

/// What mpm printed, on a shade of its own, with a button in its corner that
/// copies the whole run, like the copy button Sphinx puts on a code block.
///
/// The text starts at the leading edge of the view, on the line of the texts
/// above it. The shade starts left of that edge, by the space around the text.
struct CommandLogView: View {
    let lines: [UpgradeJob.Line]
    /// Space between the icon of the button and the right edge, as in the
    /// command line above. A log that scrolls puts its button left of its
    /// scroll bar instead.
    let iconInset: CGFloat
    /// Where a log that scrolls opens. Nil opens it at its top.
    var opensAt: UnitPoint?
    /// Makes the text that the button copies, at the click: a log can be long.
    let transcript: () -> String

    /// The copies of the last moment: see `Pasteboard.copy(_:counting:)`.
    @State private var copies = 0
    /// The width of the log, and the size of its text. A scroll bar of the
    /// legacy style takes the difference of the widths.
    @State private var width: CGFloat = 0
    @State private var textSize = CGSize.zero

    /// Tallest the log gets before it scrolls.
    private static let maxHeight: CGFloat = 140

    /// The space around the text.
    private static let padding: CGFloat = 6

    var body: some View {
        ScrollViewReader { proxy in
            FitHeightLayout(maxHeight: Self.maxHeight) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(lines) { line in
                            Text(line.text.isEmpty ? " " : line.text)
                                .font(.caption.monospaced())
                                .foregroundStyle(line.isStderr ? Color.secondary : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(line.id)
                        }
                    }
                    // A log of one line has room for the button.
                    .frame(minHeight: CopyButton.plateSide + 2 * Self.buttonGap - 2 * Self.padding)
                    .padding(Self.padding)
                    // The text never runs under the button.
                    .padding(.trailing, buttonMargin)
                    .textSelection(.enabled)
                    .onGeometryChange(for: CGSize.self) { geometry in
                        geometry.size
                    } action: { size in
                        textSize = size
                    }
                }
                .defaultScrollAnchor(opensAt)
            }
            // A shade apart from what is around the log, in either appearance.
            .background(Color.primary.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.width
            } action: { width in
                self.width = width
            }
            .overlay(alignment: .topTrailing) {
                CopyButton(name: "Copy the log", copied: copies > 0, floats: true, copy: copy)
                    .disabled(lines.isEmpty)
                    .padding(.top, Self.buttonGap + (CopyButton.plateSide - CopyButton.height) / 2)
                    .padding(.trailing, buttonInset)
            }
            // Not the number of lines, which stays at `UpgradeJob.maxLines` in a
            // long upgrade.
            .onChange(of: lines.last?.id) { _, lastID in
                if let lastID {
                    proxy.scrollTo(lastID, anchor: .bottom)
                }
            }
        }
        .padding(.leading, -Self.padding)
    }

    private func copy() {
        Pasteboard.copy(transcript(), counting: $copies)
    }

    /// The space between the plate of the button and the top of the log.
    private static let buttonGap: CGFloat = 4

    /// Space between the icon of the button and the right edge of the log. A
    /// scroll bar keeps that edge, and moves the icon left by its width, as the
    /// one of the package list moves the icons of the rows.
    private var buttonInset: CGFloat {
        let scrolls = textSize.height > Self.maxHeight
        return scrolls ? max(iconInset, OutdatedList.inset + Self.scrollerWidth) : iconInset
    }

    /// The width of a scroll bar, in the style that the user picks in System
    /// Settings.
    private static var scrollerWidth: CGFloat {
        NSScroller.scrollerWidth(for: .regular, scrollerStyle: NSScroller.preferredScrollerStyle)
    }

    /// The room at the right of the text for the button and the scroll bar. A
    /// scroll bar of the legacy style takes a strip of the log, which the text
    /// then lacks. One of the overlay style draws over the text.
    private var buttonMargin: CGFloat {
        let plate = buttonInset + (PackageRowLabel.iconWidth + CopyButton.plateSide) / 2
        return plate - max(0, width - textSize.width)
    }
}

/// A call of mpm that failed, drawn like the upgrade of a console: a title, the
/// command, how it ended, then what mpm printed. Each text starts on the line of
/// the title.
///
/// The title and its triangle take the font of the environment.
struct CommandFailureView: View {
    let title: String
    let failure: CommandFailure
    /// Width of the column of the triangle and of the prompt.
    var markWidth = ConsoleView.markWidth
    /// Space between the icons of the copy buttons and the right edge.
    let iconInset: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: ConsoleView.spacing) {
            HStack(alignment: .firstTextBaseline, spacing: ConsoleView.markSpacing) {
                ErrorTriangle()
                    .inMarkColumn(width: markWidth)
                Text(title)
            }
            if let command = failure.command {
                CommandLineView(command: command, markWidth: markWidth, iconInset: iconInset)
            }
            Group {
                Text(failure.reason)
                    .font(.caption)
                    // Red marks how a command ended. With no command, the
                    // sentence explains the title.
                    .foregroundStyle(failure.command == nil ? Color.secondary : Color.readableRed)
                    .textSelection(.enabled)
                if !failure.output.isEmpty {
                    // One text, so that a selection can take several lines. An
                    // error ends on its cause, like a traceback of Python.
                    CommandLogView(
                        lines: [UpgradeJob.Line(id: 0, text: failure.output, isStderr: true)], iconInset: iconInset,
                        opensAt: .bottom
                    ) {
                        failure.transcript
                    }
                }
            }
            .padding(.leading, markWidth + ConsoleView.markSpacing)
        }
    }
}

/// A button that copies a text, and shows a check mark for a moment after a
/// copy. Its icon takes the icon column of the panel.
struct CopyButton: View {
    /// What a click does, for the tooltip and for VoiceOver.
    let name: String
    /// Whether the check mark of a copy takes the place of the icon.
    let copied: Bool
    /// Whether the button lies over a text that scrolls: a plate then sets it
    /// apart.
    var floats = false
    /// Height of the touch area: see `TouchTarget.height`.
    var touchHeight = TouchTarget.side
    let copy: () -> Void

    /// Height of the button: the one of a line of a command, which the button
    /// then leaves as it is.
    static let height: CGFloat = 13
    static let plateSide: CGFloat = 20

    var body: some View {
        Button(action: copy) {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                // As heavy as the circles of the icon column: the sheets are
                // taller than a circle of the same font size.
                .font(.callout)
                .frame(width: PackageRowLabel.iconWidth, height: Self.height)
        }
        .buttonStyle(.plain)
        .foregroundStyle(copied ? Color.readableGreen : Color.secondary)
        .background {
            if floats {
                RoundedRectangle(cornerRadius: 5)
                    .fill(.regularMaterial)
                    .frame(width: Self.plateSide, height: Self.plateSide)
            }
        }
        .touchTarget(perform: copy, height: touchHeight)
        .help(copied ? "Copied" : name)
        .accessibilityLabel(copied ? "Copied" : name)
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
