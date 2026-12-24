import Foundation

/// The intervals between two automatic checks for outdated packages.
///
/// Each interval that the Settings offer counts a prime number of its unit:
/// minutes, hours or days, a week being 7 days. Two cycles of prime lengths
/// seldom line up, with each other or with the round cycles of other jobs, like
/// an hourly or a daily one, so a check seldom starts at the same time as them.
///
/// A check uses many resources, and a short cycle can use up the GitHub API
/// quota that Homebrew needs: the shortest interval offered is also the
/// shortest that the app waits.
public enum RefreshInterval {
    /// The intervals that the Settings offer, in hours, shortest first.
    public static let presets: [Double] = [13.0 / 60, 31.0 / 60, 2, 7, 23, 3 * 24, 5 * 24, 7 * 24]

    /// The interval when the defaults hold none, the 7 hours of the bar plugin.
    public static let defaultHours: Double = 7

    /// The shortest interval that the app waits, in hours.
    public static let minimumHours = presets[0]

    /// The interval that the app waits for a stored value, in hours: the
    /// default when the value is not positive, and the minimum when it is
    /// shorter, as when written with `defaults`.
    public static func hours(stored: Double) -> Double {
        stored > 0 ? max(stored, minimumHours) : defaultHours
    }

    /// The intervals to offer for a stored value: the presets, and the interval
    /// of that value when it is no preset, like a number of hours that the
    /// stepper of `0.4.0` stored.
    public static func choices(stored: Double) -> [Double] {
        let current = hours(stored: stored)
        return presets.contains(current) ? presets : (presets + [current]).sorted()
    }

    /// The name of an interval in its largest whole unit: `13 minutes`,
    /// `7 hours`, `3 days` or `1 week`.
    public static func label(hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        let (count, unit) =
            if minutes % minutesPerWeek == 0 {
                (minutes / minutesPerWeek, "week")
            } else if minutes % minutesPerDay == 0 {
                (minutes / minutesPerDay, "day")
            } else if minutes % 60 == 0 {
                (minutes / 60, "hour")
            } else {
                (minutes, "minute")
            }
        return "\(count) \(unit)\(count == 1 ? "" : "s")"
    }

    private static let minutesPerDay = 24 * 60
    private static let minutesPerWeek = 7 * minutesPerDay
}
