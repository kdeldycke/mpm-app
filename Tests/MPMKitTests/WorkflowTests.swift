import Foundation
import Testing

/// Rules that every GitHub workflow of the repository follows.
struct WorkflowTests {
    /// The jobs of a workflow, each with the lines under its key, comments
    /// left out. A job starts at a key indented by two spaces, under `jobs:`.
    private static func jobs(of workflow: String) -> [(name: String, body: String)] {
        let lines = workflow.components(separatedBy: "\n")
        guard let start = lines.firstIndex(of: "jobs:") else {
            return []
        }
        var jobs: [(name: String, lines: [String])] = []
        for line in lines[(start + 1)...] {
            let text = line.drop { $0 == " " }
            if text.hasPrefix("#") {
                continue
            }
            if line.count - text.count == 2, text.hasSuffix(":") {
                jobs.append((name: String(text.dropLast()), lines: []))
            } else if !jobs.isEmpty {
                jobs[jobs.count - 1].lines.append(line)
            }
        }
        return jobs.map { (name: $0.name, body: $0.lines.joined(separator: "\n")) }
    }

    /// `gh` reads the repository that a command acts on from the git remote of
    /// the working directory. A job with no checkout has no remote: there, each
    /// such command names its repository with `--repo`, unless the workflow
    /// sets `GH_REPO`, or it fails with `not a git repository`.
    @Test func ghCallsWithoutCheckoutNameTheirRepository() throws {
        let call = try NSRegularExpression(
            pattern: #"\bgh\s+(?:cache|issue|label|pr|release|ruleset|run|secret|variable|workflow)\b"#
        )
        let folder = Repository.root.appendingPathComponent(".github/workflows")
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasSuffix(".yaml") }
            .sorted()
        #expect(!files.isEmpty)
        var unnamed: [String] = []
        for file in files {
            let workflow = try String(contentsOf: folder.appendingPathComponent(file), encoding: .utf8)
            if workflow.contains("GH_REPO:") {
                continue
            }
            for job in Self.jobs(of: workflow) where !job.body.contains("actions/checkout@") {
                let body = job.body as NSString
                let starts = call.matches(in: job.body, range: NSRange(location: 0, length: body.length))
                    .map(\.range.location)
                // A call runs up to the next one, or to the end of the job.
                for (start, end) in zip(starts, starts.dropFirst() + [body.length]) {
                    let text = body.substring(with: NSRange(location: start, length: end - start))
                    if !text.contains("--repo") {
                        unnamed.append("\(file), job \(job.name): \(text.prefix { $0 != "\n" })")
                    }
                }
            }
        }
        #expect(unnamed == [])
    }
}
