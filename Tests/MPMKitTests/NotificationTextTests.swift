import Foundation
import MPMKit
import Testing

/// The texts of the notifications, and the changes between two checks that
/// they report.
struct NotificationTextTests {
    private static func package(
        _ id: String, _ installed: String? = "1.0", _ latest: String = "2.0"
    ) -> OutdatedPackage {
        OutdatedPackage(id: id, name: nil, installedVersion: installed, latestVersion: latest)
    }

    private static func snapshot(_ managers: [ManagerOutdated]) -> OutdatedSnapshot {
        OutdatedSnapshot(generatedAt: Date(timeIntervalSince1970: 0), managers: managers)
    }

    private static let brew = ManagerOutdated(
        id: "brew", name: "Homebrew Formulae", packages: [package("curl"), package("wget")], errors: []
    )

    // MARK: New packages.

    @Test func noPackageIsNewWithoutPreviousCheck() {
        #expect(Self.snapshot([Self.brew]).newPackages(since: nil).isEmpty)
    }

    @Test func firstPackageOfManagerIsNew() {
        let empty = ManagerOutdated(id: "brew", name: "Homebrew Formulae", packages: [], errors: [])
        let new = Self.snapshot([Self.brew]).newPackages(since: Self.snapshot([empty]))
        #expect(new == [Self.brew])
    }

    /// A manager that failed listed no package: its packages are not new when
    /// it answers again.
    @Test func managerThatFailedReportsNoNewPackage() {
        let failed = ManagerOutdated(id: "brew", name: "Homebrew Formulae", packages: [], errors: ["timeout"])
        #expect(Self.snapshot([Self.brew]).newPackages(since: Self.snapshot([failed])).isEmpty)
    }

    /// A manager turned on in the Settings, or installed on the Mac, since
    /// the previous check.
    @Test func managerMissingFromPreviousCheckReportsNoNewPackage() {
        let cask = ManagerOutdated(id: "cask", name: "Homebrew Cask", packages: [Self.package("firefox")], errors: [])
        #expect(Self.snapshot([Self.brew, cask]).newPackages(since: Self.snapshot([Self.brew])).isEmpty)
    }

    @Test func packageThatStaysOutdatedIsNotNew() {
        let previous = Self.snapshot([Self.brew])
        // A newer version of `curl` came out between the two checks.
        let brew = ManagerOutdated(
            id: "brew", name: "Homebrew Formulae",
            packages: [Self.package("curl", "1.0", "3.0"), Self.package("wget"), Self.package("jq")],
            errors: []
        )
        let new = Self.snapshot([brew]).newPackages(since: previous)
        #expect(new.map(\.id) == ["brew"])
        #expect(new.first?.packages.map(\.id) == ["jq"])
    }

    @Test func samePackageOfAnotherManagerIsNew() {
        let emptyCask = ManagerOutdated(id: "cask", name: "Homebrew Cask", packages: [], errors: [])
        let previous = Self.snapshot([Self.brew, emptyCask])
        let cask = ManagerOutdated(id: "cask", name: "Homebrew Cask", packages: [Self.package("curl")], errors: [])
        let new = Self.snapshot([Self.brew, cask]).newPackages(since: previous)
        #expect(new == [cask])
    }

    @Test func checkWithNoNewPackageReportsNone() {
        let previous = Self.snapshot([Self.brew])
        let brew = ManagerOutdated(id: "brew", name: "Homebrew Formulae", packages: [Self.package("curl")], errors: [])
        #expect(Self.snapshot([brew]).newPackages(since: previous).isEmpty)
    }

    // MARK: Newly failing managers.

    @Test func managerThatKeepsFailingIsNotNew() {
        let failing = ManagerOutdated(id: "npm", name: "npm", packages: [], errors: ["timeout"])
        let previous = Self.snapshot([failing])
        let again = ManagerOutdated(id: "npm", name: "npm", packages: [], errors: ["another error"])
        #expect(Self.snapshot([again]).newlyFailingManagers(since: previous).isEmpty)
        #expect(Self.snapshot([again]).newlyFailingManagers(since: nil) == [again])
    }

    @Test func managerThatStartsFailingIsNew() {
        let previous = Self.snapshot([Self.brew])
        let failing = ManagerOutdated(id: "brew", name: "Homebrew Formulae", packages: [], errors: ["timeout"])
        #expect(Self.snapshot([failing]).newlyFailingManagers(since: previous) == [failing])
    }

    // MARK: Texts.

    @Test func noTextWithoutNewPackage() {
        #expect(NotificationText.newOutdated([]) == nil)
    }

    @Test func onePackageShowsItsVersions() {
        let manager = ManagerOutdated(
            id: "brew", name: "Homebrew Formulae", packages: [Self.package("curl")], errors: [])
        #expect(
            NotificationText.newOutdated([manager])
                == NotificationText(
                    title: "1 new outdated package", body: "curl 1.0 → 2.0"
                ))
    }

    @Test func onePackageWithoutInstalledVersion() {
        let manager = ManagerOutdated(
            id: "brew", name: "Homebrew Formulae", packages: [Self.package("curl", nil)], errors: []
        )
        #expect(NotificationText.newOutdated([manager])?.body == "curl 2.0")
    }

    @Test(arguments: [
        (["curl", "wget"], "curl and wget"),
        (["curl", "jq", "wget"], "curl, jq and wget"),
        (["curl", "jq", "tree", "wget"], "curl, jq, tree and wget"),
        (["curl", "git", "jq", "tree", "wget"], "curl, git, jq and 2 more"),
    ])
    func packagesListTheirNames(ids: [String], body: String) {
        let manager = ManagerOutdated(
            id: "brew", name: "Homebrew Formulae", packages: ids.map { Self.package($0) }, errors: [])
        let text = NotificationText.newOutdated([manager])
        #expect(text?.title == "\(ids.count) new outdated packages")
        #expect(text?.body == body)
    }

    @Test func oneFailingManagerQuotesItsFirstError() {
        let failing = ManagerOutdated(id: "npm", name: "npm", packages: [], errors: ["timeout", "second"])
        #expect(
            NotificationText.failedManagers([Self.brew, failing])
                == NotificationText(
                    title: "A check failed", body: "npm: timeout"
                ))
        #expect(NotificationText.failedManagers([Self.brew]) == nil)
    }

    /// The last line of mpm names the cause, after a usage or a traceback.
    @Test func failedCheckNamesItsCause() {
        let usage = "Usage: mpm [OPTIONS] COMMAND [ARGS]...\n\nError: 'soon' is not a valid integer range."
        let failure = CommandFailure(
            MPMServiceError.commandFailed(arguments: ["outdated"], exitCode: 2, stderr: usage))
        #expect(
            NotificationText.failedCheck(failure)
                == NotificationText(
                    title: "A check failed",
                    body: "mpm exited with code 2.\nError: 'soon' is not a valid integer range."
                ))
    }

    @Test func failedCheckWithoutOutputGivesItsReason() {
        let failure = CommandFailure(MPMServiceError.emptyOutput)
        #expect(NotificationText.failedCheck(failure).body == "mpm produced no output.")
    }

    @Test func failingManagersAreNamed() {
        let npm = ManagerOutdated(id: "npm", name: "npm", packages: [], errors: ["timeout"])
        let pip = ManagerOutdated(id: "pip", name: "pip", packages: [], errors: ["no network"])
        #expect(NotificationText.failedManagers([npm, pip])?.body == "npm and pip reported errors.")
    }

    // MARK: Upgrades.

    /// A report as `mpm --table-format json upgrade` prints it.
    private static func report(
        _ rows: [(manager: String, id: String, from: String, to: String, status: String)]
    ) -> ChangeReport? {
        let managers = Dictionary(grouping: rows) { $0.manager }.map { manager, rows in
            let packages = rows.map { row in
                #"{"id": "\#(row.id)", "name": null, "from_version": "\#(row.from)", "#
                    + #""to_version": "\#(row.to)", "status": "\#(row.status)"}"#
            }
            return #""\#(manager)": {"packages": [\#(packages.joined(separator: ", "))], "errors": []}"#
        }
        return ChangeReport.decode(Data("{\(managers.joined(separator: ", "))}".utf8))
    }

    @Test func upgradeOfOnePackage() {
        let report = Self.report([("npm", "typescript", "5.9.2", "5.9.3", "upgraded")])
        #expect(
            NotificationText.finishedUpgrade(
                title: "Upgrade typescript", succeeded: true, detail: nil, report: report
            ) == NotificationText(title: "Upgrade typescript", body: "typescript 5.9.2 → 5.9.3: upgraded"))
    }

    @Test func upgradeCountsItsOutcomes() {
        let report = Self.report([
            ("brew", "curl", "1.0", "2.0", "upgraded"),
            ("brew", "jq", "1.0", "2.0", "still outdated"),
            ("npm", "typescript", "5.9.2", "5.9.3", "upgraded"),
            ("uvx", "pycowsay", "0.0.0.1", "0.0.0.2", "a later word"),
            ("brew", "wget", "1.0", "2.0", "cooldown"),
        ])
        #expect(
            NotificationText.finishedUpgrade(
                title: "Upgrade everything", succeeded: true, detail: nil, report: report
            ).body == "2 upgraded, 1 cooldown, 1 still outdated, 1 a later word")
    }

    @Test func upgradeThatChangedNothing() {
        let report = Self.report([])
        #expect(
            NotificationText.finishedUpgrade(
                title: "Upgrade all npm packages", succeeded: true, detail: nil, report: report
            ).body == "No package changed.")
    }

    /// mpm exits with code 0 when a manager fails in an upgrade of several
    /// packages: the error of the manager then says why no package changed.
    @Test func upgradeThatChangedNothingGivesItsFirstError() {
        let report = ChangeReport.decode(
            Data(#"{"npm": {"packages": [], "errors": ["timeout", "no network"]}}"#.utf8))
        #expect(
            NotificationText.finishedUpgrade(
                title: "Upgrade everything", succeeded: true, detail: nil, report: report
            ).body == "npm: timeout")
    }

    @Test func upgradeWithoutReport() {
        #expect(
            NotificationText.finishedUpgrade(
                title: "Upgrade everything", succeeded: true, detail: nil, report: nil
            ).body == "The upgrade ended.")
    }

    @Test func failedUpgradeGivesItsReason() {
        #expect(
            NotificationText.finishedUpgrade(
                title: "Upgrade typescript", succeeded: false, detail: "mpm exited with code 1.", report: nil
            ) == NotificationText(title: "Upgrade typescript", body: "Failed: mpm exited with code 1."))
    }

    @Test func appUpdateNamesItsVersion() {
        #expect(NotificationText.appUpdate(version: "0.4.2").title == "mpm.app 0.4.2 is available")
    }
}
