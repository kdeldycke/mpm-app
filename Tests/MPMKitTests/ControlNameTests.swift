import Foundation
import Testing

/// VoiceOver reads a control with a symbol and no text by the name that Apple
/// gave the symbol, like *Gear Shape* for the button that opens the Settings:
/// each such control of the app names itself.
struct ControlNameTests {
    /// The buttons and the links of a source whose label draws an image and no
    /// text, each as its line number and its modifiers.
    ///
    /// `swift format` closes a label on a line of its own, at the indentation of
    /// the control, and writes the modifiers under it.
    private static func symbolControls(in source: String) throws -> [(line: Int, modifiers: String)] {
        let opening = try NSRegularExpression(
            pattern: #"^ *(return )?(Button\(action: .+\)|Link\(destination: .+\)|\} label:) \{$"#
        )
        let lines = source.components(separatedBy: "\n")
        let indents = lines.map { line in line.prefix { $0 == " " }.count }
        return lines.indices.compactMap { start in
            let line = lines[start]
            guard opening.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil,
                let end = lines.indices.dropFirst(start + 1).first(where: { indents[$0] <= indents[start] })
            else {
                return nil
            }
            let label = lines[(start + 1)..<end].joined(separator: "\n")
            guard label.contains("Image("), !label.contains("Text("), !label.contains("Label(") else {
                return nil
            }
            let modifiers = lines.indices.dropFirst(end + 1).prefix { index in
                indents[index] > indents[start]
                    || indents[index] == indents[start]
                        && [".", ")", "}"].contains(lines[index].dropFirst(indents[index]).prefix(1))
            }
            return (line: start + 1, modifiers: modifiers.map { lines[$0] }.joined(separator: "\n"))
        }
    }

    @Test func eachControlWithoutTextNamesItself() throws {
        let folder = Repository.root.appendingPathComponent("Sources/mpm-app")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".swift") }
            .sorted()
        var controls = 0
        var unnamed: [String] = []
        for file in files {
            let source = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
            for control in try Self.symbolControls(in: source) {
                controls += 1
                if !control.modifiers.contains(".accessibilityLabel(") {
                    unnamed.append("\(file):\(control.line)")
                }
            }
        }
        #expect(controls > 0)
        #expect(unnamed == [])
    }
}
