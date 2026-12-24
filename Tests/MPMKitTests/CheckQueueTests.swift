import MPMKit
import Testing

/// What happens on the Mac, in order.
enum CheckEvent: Sendable {
    /// The timer, a wake or a click asks for a check.
    case request
    /// The upgrade of a package ends.
    case upgrade(String)
    /// The running check ends.
    case end
    /// The user stops the running check.
    case stop
}

/// A Mac with outdated packages, and the panel that lists what the last check
/// read. A check reads the Mac when it starts: the worst case, where mpm asks
/// a manager before an upgrade ends.
private struct Bench {
    /// The packages of the Mac that are outdated.
    var outdated: Set<String>
    /// The packages that the panel lists.
    var listed: Set<String>
    var checks = CheckQueue()
    /// What the running check read when it started.
    var reading: Set<String>?
    /// The checks that started.
    var started = 0

    init(outdated: Set<String>) {
        self.outdated = outdated
        listed = outdated
    }

    mutating func play(_ event: CheckEvent) {
        switch event {
        case .request:
            if checks.request() {
                start()
            }
        case let .upgrade(package):
            outdated.remove(package)
            if checks.requestAfterUpgrade() {
                start()
            }
        case .end:
            listed = reading ?? listed
            next()
        case .stop:
            // A stopped check changes nothing in the panel.
            next()
        }
    }

    /// Ends each check that runs, and each check that waits.
    mutating func settle() {
        while checks.isRunning {
            play(.end)
        }
    }

    private mutating func next() {
        reading = nil
        if checks.finish() {
            start()
        }
    }

    private mutating func start() {
        reading = outdated
        started += 1
    }
}

/// Once the checks end, the panel lists no package that an upgrade upgraded,
/// whenever the upgrade ends.
struct CheckQueueTests {
    /// The order of the upgrades and the checks, then how many checks start.
    private static let timings: [([CheckEvent], Int)] = [
        // The upgrade ends between two checks: a check starts at once.
        ([.upgrade("cherry")], 1),
        // The upgrade ends during a check that started before it.
        ([.request, .upgrade("cherry"), .end], 2),
        // The user stops that check.
        ([.request, .upgrade("cherry"), .stop], 2),
        // Two upgrades end during one check: one check follows it.
        ([.request, .upgrade("cherry"), .upgrade("plum"), .end], 2),
        // A second upgrade ends during the check that follows the first.
        ([.upgrade("cherry"), .upgrade("plum")], 2),
        // A request during a check gets the answer of that check.
        ([.request, .request, .end], 1),
    ]

    @Test(arguments: CheckQueueTests.timings)
    func upgradedPackagesLeaveTheList(events: [CheckEvent], checks: Int) {
        var bench = Bench(outdated: ["apple", "cherry", "plum"])
        for event in events {
            bench.play(event)
        }
        bench.settle()
        #expect(bench.listed.sorted() == bench.outdated.sorted())
        #expect(bench.started == checks)
    }
}
