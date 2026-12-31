import Foundation

/// The title and the body of a notification of the app.
///
/// Each event of the *Notifications* pane of the Settings has a builder here.
/// The app posts the text only when the switch of its event is on. The text
/// is plain: Notification Center shows a Markdown mark, like a backtick
/// around a name, as typed.
public struct NotificationText: Equatable, Sendable {
    public let title: String
    public let body: String

    public init(title: String, body: String) {
        self.title = title
        self.body = body
    }

    /// The most package names that a body lists before it counts the others.
    static let maxNames = 4

    /// The order in which the body of an upgrade counts its outcomes: the
    /// words of mpm. A word that a later mpm adds comes after these.
    static let outcomeOrder = [
        "upgraded", "downgraded", "installed", "removed", "cooldown", "no password", "still outdated",
    ]

    /// Packages that a check found outdated, and that the check before it did
    /// not list. `nil` when there are none.
    ///
    /// The body names one package with its versions, and more packages by
    /// their names alone.
    public static func newOutdated(_ managers: [ManagerOutdated]) -> NotificationText? {
        let packages = managers.flatMap(\.packages)
        guard let first = packages.first else {
            return nil
        }
        guard packages.count > 1 else {
            return NotificationText(
                title: "1 new outdated package",
                body: "\(first.displayName) \(versions(first.installedVersion, first.latestVersion))"
            )
        }
        return NotificationText(
            title: "\(packages.count) new outdated packages", body: listed(packages.map(\.displayName))
        )
    }

    private static let failedCheckTitle = "A check failed"

    /// A check that mpm could not run to its end.
    ///
    /// The body gives the last line of the output, where mpm names the cause:
    /// Notification Center shows a few lines only. The panel shows the rest.
    public static func failedCheck(_ failure: CommandFailure) -> NotificationText {
        let cause = failure.output.split(whereSeparator: \.isNewline).last.map(String.init)
        return NotificationText(
            title: failedCheckTitle, body: [failure.reason, cause].compactMap { $0 }.joined(separator: "\n")
        )
    }

    /// Managers that reported errors in a check, and none in the check before
    /// it. `nil` when there are none.
    ///
    /// The body quotes the first error of a single manager, and names more
    /// managers by their IDs.
    public static func failedManagers(_ managers: [ManagerOutdated]) -> NotificationText? {
        let failing = managers.filter { !$0.errors.isEmpty }
        guard let first = failing.first else {
            return nil
        }
        guard failing.count > 1 else {
            return NotificationText(title: failedCheckTitle, body: "\(first.id): \(first.errors[0])")
        }
        return NotificationText(title: failedCheckTitle, body: "\(listed(failing.map(\.id))) reported errors.")
    }

    /// An upgrade that ended, under the title of its console.
    ///
    /// The body gives the one change of the report with its versions, or
    /// counts the outcomes of more changes. With no change, it gives the first
    /// error of the managers: mpm exits with code 0 when one of them fails. A
    /// failed upgrade gives the reason.
    public static func finishedUpgrade(
        title: String, succeeded: Bool, detail: String?, report: ChangeReport?
    ) -> NotificationText {
        guard succeeded else {
            return NotificationText(title: title, body: "Failed: \(detail ?? "mpm reported an error.")")
        }
        guard let report else {
            return NotificationText(title: title, body: "The upgrade ended.")
        }
        guard let change = report.changes.first else {
            return NotificationText(title: title, body: report.errors.first ?? "No package changed.")
        }
        guard report.changes.count > 1 else {
            let line = [change.displayName, versions(change.fromVersion, change.toVersion)]
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            return NotificationText(title: title, body: "\(line): \(change.status)")
        }
        var counts: [String: Int] = [:]
        var order = outcomeOrder
        for change in report.changes {
            counts[change.status, default: 0] += 1
            if !order.contains(change.status) {
                order.append(change.status)
            }
        }
        let summary = order.compactMap { status in
            counts[status].map { "\($0) \(status)" }
        }
        return NotificationText(title: title, body: summary.joined(separator: ", "))
    }

    /// An update of mpm.app that the panel offers.
    public static func appUpdate(version: String) -> NotificationText {
        NotificationText(title: "mpm.app \(version) is available", body: "Click to see the update.")
    }

    /// The versions of a package around an arrow, without the ones that mpm
    /// does not know.
    private static func versions(_ from: String?, _ to: String?) -> String {
        [from, to].compactMap { $0 }.joined(separator: " → ")
    }

    /// Names in a sentence: `a, b and c`, or the first ones and a count of
    /// the others past `maxNames`.
    static func listed(_ names: [String]) -> String {
        if names.count > maxNames {
            let shown = names.prefix(maxNames - 1).joined(separator: ", ")
            return "\(shown) and \(names.count - maxNames + 1) more"
        }
        guard names.count > 1 else {
            return names.first ?? ""
        }
        return names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
    }
}

// MARK: Changes between two checks.

extension OutdatedSnapshot {
    /// The packages of this check that `previous` does not list, by manager.
    ///
    /// A package is known by its ID in its manager: a package that stays
    /// outdated is not new, even when a newer version comes out.
    ///
    /// Only a manager that `previous` lists with no error can report new
    /// packages. mpm lists each manager that it checks, also with no outdated
    /// package. A manager that failed listed none, and a manager that was off
    /// or missing from the Mac is not listed: with them as the reference, each
    /// of their packages would read as new once they answer. With no previous
    /// check, no package is new.
    public func newPackages(since previous: OutdatedSnapshot?) -> [ManagerOutdated] {
        let references = Dictionary(
            (previous?.managers ?? [])
                .filter { $0.errors.isEmpty }
                .map { ($0.id, Set($0.packages.map(\.id))) },
            uniquingKeysWith: { $0.union($1) }
        )
        return managers.compactMap { manager in
            guard let known = references[manager.id] else {
                return nil
            }
            let packages = manager.packages.filter { !known.contains($0.id) }
            guard !packages.isEmpty else {
                return nil
            }
            return ManagerOutdated(id: manager.id, name: manager.name, packages: packages, errors: [])
        }
    }

    /// The managers of this check that report errors, and that reported none
    /// in `previous`. With no previous check, each manager with errors.
    public func newlyFailingManagers(since previous: OutdatedSnapshot?) -> [ManagerOutdated] {
        let failing = Set((previous?.managers ?? []).filter { !$0.errors.isEmpty }.map(\.id))
        return managers.filter { !$0.errors.isEmpty && !failing.contains($0.id) }
    }
}
