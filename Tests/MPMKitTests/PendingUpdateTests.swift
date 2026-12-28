import MPMKit
import Testing

private let update = PendingUpdate(version: "0.3.3", build: "121")

/// The panel offers an update from the check that finds it, until the user acts
/// on it.
struct PendingUpdateTests {
    @Test(
        arguments: [
            (PendingUpdate.Event.found(update, automaticDownloads: false), update),
            // Sparkle downloads the update, and installs it when the app quits.
            (.found(update, automaticDownloads: true), nil),
            (.reminded(update), update),
            // Remind Me Later keeps the offer.
            (.dismissed(update), update),
            (.installing, nil),
            (.skipped, nil),
            (.notFound, nil),
        ] as [(PendingUpdate.Event, PendingUpdate?)])
    func offers(event: PendingUpdate.Event, expected: PendingUpdate?) {
        #expect(PendingUpdate.offered(after: event) == expected)
    }

    @Test(arguments: [
        // The update waits.
        ("117", true),
        // Sparkle installed the update.
        ("121", false),
        // A newer build came in another way, like with Homebrew.
        ("130", false),
    ])
    func restoresWhileNewer(runningBuild: String, kept: Bool) {
        let restored = PendingUpdate.restored(update, runningBuild: runningBuild) { build, other in
            Int(build)! > Int(other)!
        }
        #expect(restored == (kept ? update : nil))
    }

    @Test func restoresNothingUnsaved() {
        #expect(PendingUpdate.restored(nil, runningBuild: "117") { _, _ in true } == nil)
    }

    @Test func readsItsSavedForm() {
        #expect(PendingUpdate(dictionary: update.dictionary) == update)
    }

    @Test func ignoresAnIncompleteSave() {
        #expect(PendingUpdate(dictionary: ["version": "0.3.3"]) == nil)
    }
}
