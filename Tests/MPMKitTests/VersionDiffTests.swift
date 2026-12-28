import Foundation
import MPMKit
import Testing

/// One case of mpm's `tests/version-diff-cases.json` corpus, copied into the
/// fixtures so the port in `VersionDiff` splits like mpm does.
struct VersionDiffCase: Decodable, Sendable, CustomTestStringConvertible {
    let id: String
    let installed: String
    let latest: String
    let prefix: String
    let oldSuffix: String
    let newSuffix: String

    var testDescription: String {
        id
    }
}

private let corpus: [VersionDiffCase] = {
    guard
        let url = Bundle.module.url(forResource: "version-diff-cases", withExtension: "json", subdirectory: "Fixtures"),
        let data = try? Data(contentsOf: url),
        let cases = try? JSONDecoder().decode([VersionDiffCase].self, from: data)
    else {
        return []
    }
    return cases
}()

struct VersionDiffTests {
    @Test func corpusLoads() {
        #expect(corpus.count >= 20)
    }

    @Test(arguments: corpus)
    func splitMatchesMPM(_ item: VersionDiffCase) {
        let split = VersionDiff.split(item.installed, item.latest)
        #expect(split.prefix == item.prefix)
        #expect(split.oldSuffix == item.oldSuffix)
        #expect(split.newSuffix == item.newSuffix)
    }

    @Test func elideKeepsVersionsThatFit() {
        let elided = VersionDiff.elide("2026-11-05", "2026-12-03")
        #expect(elided.old == "2026-11-05")
        #expect(elided.new == "2026-12-03")
    }

    @Test func elideCutsTheEnd() {
        let elided = VersionDiff.elide(
            "18.19841.1,8de9990d09702d40816f7eba4cbf8cdb52d52f5b",
            "18.35363.2,46c892d3651cef29a7cebafbbdd8b13e91f4be30"
        )
        #expect(elided.old == "18.19841.1,8de999…")
        #expect(elided.new == "18.35363.2,46c892…")
    }

    /// Cutting the end would leave two equal strings: the common start goes
    /// instead, and the `…` sits on the gray-to-colored boundary.
    @Test func elideCutsTheStartWhenOnlyTheEndDiffers() {
        let elided = VersionDiff.elide("2.6.0-2.suse1699.10", "2.6.0-2.suse1699.11")
        #expect(elided.old == "2.6.0-2.suse16….10")
        #expect(elided.new == "2.6.0-2.suse16….11")
        #expect(VersionDiff.split(elided.old, elided.new).prefix == "2.6.0-2.suse16")
    }

    @Test(arguments: [0, 1])
    func elideTreatsATinyWidthAsNoLimit(width: Int) {
        let long = "18.19841.1,8de9990d09702d40816f7eba4cbf8cdb52d52f5b"
        let elided = VersionDiff.elide(long, "1.0", width: width)
        #expect(elided.old == long)
    }
}
