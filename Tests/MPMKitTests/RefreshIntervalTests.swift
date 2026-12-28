import MPMKit
import Testing

/// The intervals between two automatic checks.
struct RefreshIntervalTests {
    /// Each preset counts a prime number of minutes, hours or days, a week
    /// being 7 days.
    @Test(arguments: RefreshInterval.presets)
    func presetIsPrime(hours: Double) {
        let minutes = Int((hours * 60).rounded())
        let count = minutes % (24 * 60) == 0 ? minutes / (24 * 60) : minutes % 60 == 0 ? minutes / 60 : minutes
        #expect(isPrime(count), "\(RefreshInterval.label(hours: hours)) counts \(count) of its unit")
    }

    @Test func presetsGrow() {
        #expect(RefreshInterval.presets == RefreshInterval.presets.sorted())
        #expect(Set(RefreshInterval.presets).count == RefreshInterval.presets.count)
    }

    @Test func defaultIsPreset() {
        #expect(RefreshInterval.presets.contains(RefreshInterval.defaultHours))
    }

    @Test func minimumIsShortestPreset() {
        #expect(RefreshInterval.minimumHours == RefreshInterval.presets.min())
    }

    @Test(
        arguments: [
            // Nothing stored.
            (0, 7),
            (-3, 7),
            // Shorter than the shortest preset, as written with `defaults`.
            (0.1, 13.0 / 60),
            (13.0 / 60, 13.0 / 60),
            // A value of the stepper of `0.4.0`.
            (12, 12),
        ] as [(Double, Double)])
    func hours(stored: Double, expected: Double) {
        #expect(RefreshInterval.hours(stored: stored) == expected)
    }

    @Test func choicesArePresets() {
        #expect(RefreshInterval.choices(stored: 7) == RefreshInterval.presets)
        #expect(RefreshInterval.choices(stored: 0) == RefreshInterval.presets)
    }

    @Test func choicesKeepStoredValue() {
        let choices = RefreshInterval.choices(stored: 12)
        #expect(choices.contains(12))
        #expect(choices.count == RefreshInterval.presets.count + 1)
        #expect(choices == choices.sorted())
    }

    @Test(
        arguments: [
            (13.0 / 60, "13 minutes"),
            (1, "1 hour"),
            (7, "7 hours"),
            (36, "36 hours"),
            (48, "2 days"),
            (72, "3 days"),
            (168, "1 week"),
        ] as [(Double, String)])
    func label(hours: Double, expected: String) {
        #expect(RefreshInterval.label(hours: hours) == expected)
    }
}

private func isPrime(_ number: Int) -> Bool {
    number > 1 && !(2..<number).contains { number % $0 == 0 }
}
