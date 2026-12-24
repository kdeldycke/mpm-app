/// The checks for outdated packages: one runs at a time, and one more can wait
/// for its end.
///
/// A request that comes during a check gets the answer of that check, except
/// the request of an upgrade that ends. The check that runs started before the
/// end of the upgrade, and its answer can still list the packages that the
/// upgrade upgraded. So that request waits, and its check starts once the
/// running one ends, stopped or not.
public struct CheckQueue: Equatable, Sendable {
    /// Whether a check runs.
    public private(set) var isRunning = false
    /// Whether a check waits for the end of the running one.
    public private(set) var isWaiting = false

    public init() {}

    /// Asks for a check, and tells whether it starts now. A check that runs
    /// answers the request in its place.
    public mutating func request() -> Bool {
        guard !isRunning else {
            return false
        }
        isRunning = true
        return true
    }

    /// Asks for a check once an upgrade ended, and tells whether it starts
    /// now. During a check, it waits for the end of that check.
    public mutating func requestAfterUpgrade() -> Bool {
        guard !isRunning else {
            isWaiting = true
            return false
        }
        isRunning = true
        return true
    }

    /// Ends the running check, stopped or not, and tells whether the check
    /// that waits starts now.
    public mutating func finish() -> Bool {
        isRunning = isWaiting
        isWaiting = false
        return isRunning
    }
}
