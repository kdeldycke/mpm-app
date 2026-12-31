import Foundation
import MPMKit
import Testing

private func fixture(_ name: String) throws -> Data {
    let url = try #require(
        Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
    )
    return try Data(contentsOf: url)
}

struct ModelsTests {
    @Test func outdatedSnapshotDecoding() throws {
        let snapshot = try OutdatedSnapshot.decode(fixture("outdated"))

        #expect(snapshot.managers.count == 3)
        #expect(snapshot.managers.map(\.id) == ["brew", "cask", "npm"])
        #expect(snapshot.totalOutdated == 4)
        #expect(snapshot.totalErrors == 1)
        #expect(snapshot.activeManagers.count == 3)

        let brew = try #require(snapshot.managers.first)
        #expect(brew.name == "Homebrew Formulae")
        let git = try #require(brew.packages.first)
        #expect(git.id == "git")
        #expect(git.installedVersion == "2.49.0")
        #expect(git.latestVersion == "2.50.1")

        // `name: null` must decode: brew and cask report every package by its
        // id alone.
        #expect(git.name == nil)
        #expect(git.displayName == "git")
        let npm = try #require(snapshot.managers.first { $0.id == "npm" })
        #expect(npm.packages.first?.name == "npm")

        // `installed_version: null` must decode, mirroring mpm's output.
        let cask = try #require(snapshot.managers.first { $0.id == "cask" })
        #expect(cask.packages.first?.installedVersion == nil)
        #expect(cask.errors.count == 1)
    }

    @Test func outdatedSnapshotRoundTripsThroughCache() throws {
        let snapshot = try OutdatedSnapshot.decode(fixture("outdated"))
        let encoded = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(OutdatedSnapshot.self, from: encoded)
        #expect(decoded == snapshot)
    }

    @Test func managersInventoryDecoding() throws {
        let inventory = try ManagerInfo.decodeInventory(fixture("managers"))

        #expect(inventory.count == 5)
        #expect(inventory.map(\.id) == ["brew", "cask", "composer", "gem", "mas"])

        let brew = try #require(inventory.first)
        #expect(brew.available)
        #expect(brew.cliPath == "/opt/homebrew/bin/brew")
        #expect(brew.version == "6.0.1-20-gc20ffd4")

        let composer = try #require(inventory.first { $0.id == "composer" })
        #expect(!composer.available)
        #expect(composer.cliPath == nil)
        #expect(composer.version == nil)
    }

    /// The fixture holds `composer` as a manager that mpm does not find, and
    /// no `apple` nor `pear`.
    @Test(arguments: [
        ([], []),
        (["gem"], []),
        (["composer"], ["composer"]),
        (["pear", "composer", "apple", "gem"], ["apple", "composer", "pear"]),
    ])
    func managersWithARuleAreListedWhenMissing(ruled: [String], missing: [String]) throws {
        let inventory = try ManagerInfo.decodeInventory(fixture("managers"))
        let listed = ManagerInfo.listed(in: inventory, ruled: Set(ruled))
        #expect(listed.map(\.id) == ["brew", "cask", "gem", "mas"] + missing)
        #expect(listed.filter { !$0.available }.map(\.id) == missing)
        // An ID that mpm does not know stands for the name, and has no page.
        for manager in listed where !inventory.contains(manager) {
            #expect(manager.name == manager.id)
            #expect(!manager.supported)
        }
    }

    @Test(arguments: [nil, ""])
    func displayNameFallsBackToID(name: String?) {
        let package = OutdatedPackage(id: "pkg-id", name: name, installedVersion: "1.0", latestVersion: "2.0")
        #expect(package.displayName == "pkg-id")
    }

    /// Two managers with packages, a third with an error only: `mas` names its
    /// packages, the others know them by their ID alone.
    private static let pantry = OutdatedSnapshot(managers: [
        ManagerOutdated(
            id: "brew",
            name: "Homebrew Formulae",
            packages: ["apple", "pineapple", "cherry"].map {
                OutdatedPackage(id: $0, name: nil, installedVersion: "1.0", latestVersion: "2.0")
            },
            errors: []
        ),
        ManagerOutdated(
            id: "mas",
            name: "Mac App Store",
            packages: [
                OutdatedPackage(id: "1234", name: "Crème brûlée", installedVersion: "1.0", latestVersion: "2.0"),
                OutdatedPackage(id: "5678", name: "Apple pie", installedVersion: "1.0", latestVersion: "2.0"),
            ],
            errors: ["Error: the oven is cold."]
        ),
        ManagerOutdated(id: "npm", name: "Node npm", packages: [], errors: ["Error: no flour left."]),
    ])

    /// A query, then the packages it shows.
    private static let searches: [(String, [String])] = [
        // Packages, by their name or their ID.
        ("apple", ["brew/apple", "brew/pineapple", "mas/5678"]),
        ("APPLE", ["brew/apple", "brew/pineapple", "mas/5678"]),
        ("creme", ["mas/1234"]),
        ("1234", ["mas/1234"]),
        ("pie  apple", ["mas/5678"]),
        ("apple cherry", []),
        ("plum", []),
        // Managers, by their ID or their name: all their packages.
        ("brew", ["brew/apple", "brew/pineapple", "brew/cherry"]),
        ("mac store", ["mas/1234", "mas/5678"]),
        // A manager with errors and no package shows nothing.
        ("npm", []),
        // A manager and a package.
        ("homebrew cherry", ["brew/cherry"]),
        ("store pie", ["mas/5678"]),
        // No word: every package.
        ("", ["brew/apple", "brew/pineapple", "brew/cherry", "mas/1234", "mas/5678"]),
        (" ", ["brew/apple", "brew/pineapple", "brew/cherry", "mas/1234", "mas/5678"]),
    ]

    @Test(arguments: ModelsTests.searches)
    func managersMatchingQuery(query: String, packages: [String]) {
        let managers = Self.pantry.managers(matching: query)
        #expect(managers.flatMap { manager in manager.packages.map { "\(manager.id)/\($0.id)" } } == packages)
        #expect(managers.allSatisfy { !$0.packages.isEmpty && $0.errors.isEmpty })
    }
}

struct MPMServiceCommandTests {
    @Test func parseVersion() {
        #expect(MPMService.parseVersion(from: "mpm, version 6.5.1") == "6.5.1")
        #expect(MPMService.parseVersion(from: "mpm, version 6.6.0.dev0") == "6.6.0")
        #expect(MPMService.parseVersion(from: "v2.49") == "2.49")
        #expect(MPMService.parseVersion(from: "no version here") == nil)
        #expect(MPMService.parseVersion(from: "") == nil)
    }

    @Test func selectorFlags() {
        #expect(MPMService.selectorFlags(for: []) == [])
        #expect(MPMService.selectorFlags(for: ["brew", "npm"]) == ["--brew", "--npm"])
    }

    @Test func upgradeArguments() {
        #expect(
            MPMService.upgradeOneArguments(managerID: "brew", packageID: "git")
                == ["--no-color", "--brew", "upgrade", "git"]
        )
        #expect(
            MPMService.upgradeManagerArguments(managerID: "npm")
                == ["--no-color", "--npm", "upgrade", "--all"]
        )
        #expect(
            MPMService.upgradeEverythingArguments(selection: .allow(["brew", "npm"]))
                == ["--no-color", "--brew", "--npm", "upgrade", "--all"]
        )
        #expect(
            MPMService.upgradeEverythingArguments(selection: .block(["cpan"]))
                == ["--no-color", "--no-cpan", "upgrade", "--all"]
        )
        #expect(
            MPMService.upgradeEverythingArguments(selection: .all)
                == ["--no-color", "upgrade", "--all"]
        )
    }

    @Test func managerSelection() {
        #expect(ManagerSelection.all.flags == [])
        #expect(ManagerSelection.allow(["brew", "npm"]).flags == ["--brew", "--npm"])
        #expect(ManagerSelection.block(["cpan", "gem"]).flags == ["--no-cpan", "--no-gem"])
        // An empty allow list must not run: no selector at all means every manager.
        #expect(ManagerSelection.allow([]).coversNothing)
        #expect(!ManagerSelection.block([]).coversNothing)
        #expect(!ManagerSelection.all.coversNothing)
    }

    /// Whether an mpm call with this selection covers a manager.
    private func covers(_ selection: ManagerSelection, _ managerID: String) -> Bool {
        switch selection {
        case .all:
            return true
        case .allow(let managerIDs):
            return managerIDs.contains(managerID)
        case .block(let managerIDs):
            return !managerIDs.contains(managerID)
        }
    }

    @Test(arguments: [
        (ManagerPolicy.acceptAll, ManagerRule.followPolicy, true),
        (.acceptAll, .accept, true),
        (.acceptAll, .block, false),
        (.blockAll, .followPolicy, false),
        (.blockAll, .accept, true),
        (.blockAll, .block, false),
    ])
    func managerRuleDecidesBeforeThePolicy(policy: ManagerPolicy, rule: ManagerRule, used: Bool) {
        var rules = ManagerRules(policy: policy, accepted: "cask", blocked: "gem")
        rules["npm"] = rule
        #expect(rules["npm"] == rule)
        #expect(rules.uses("npm") == used)
        #expect(covers(rules.selection, "npm") == used)
        // The other managers keep their rules, and a manager found later
        // follows the policy.
        #expect(covers(rules.selection, "cask"))
        #expect(!covers(rules.selection, "gem"))
        #expect(covers(rules.selection, "uv") == (policy == .acceptAll))
    }

    @Test func managerRulesSelection() {
        #expect(ManagerRules(policy: .acceptAll).selection == .all)
        // `--brew` would drop the managers that follow the policy.
        #expect(ManagerRules(policy: .acceptAll, accepted: "brew").selection == .all)
        #expect(ManagerRules(policy: .acceptAll, blocked: "gem, cpan").selection == .block(["cpan", "gem"]))
        #expect(ManagerRules(policy: .blockAll, accepted: "npm,brew").selection == .allow(["brew", "npm"]))
        #expect(ManagerRules(policy: .blockAll, blocked: "brew").selection.coversNothing)
    }

    @Test(arguments: [
        // The rules of *Select None*, then the same ones with a manager left.
        (ManagerRules(policy: .acceptAll, blocked: "brew,npm"), ["brew", "npm"], true),
        (ManagerRules(policy: .acceptAll, blocked: "brew,npm"), ["brew", "npm", "uv"], false),
        (ManagerRules(policy: .acceptAll, blocked: "brew,npm"), [], false),
        (ManagerRules(policy: .blockAll), [], true),
        (ManagerRules(policy: .blockAll, accepted: "npm"), ["brew", "npm"], false),
        // The one manager on *Accept* is not on the Mac.
        (ManagerRules(policy: .blockAll, accepted: "npm"), ["brew"], true),
    ])
    func rulesThatBlockEveryManager(rules: ManagerRules, found: [String], blocked: Bool) {
        #expect(rules.blockEveryManager(of: Set(found)) == blocked)
    }

    @Test(arguments: [ManagerPolicy.acceptAll, .blockAll])
    func managerInBothListsIsBlocked(policy: ManagerPolicy) {
        let rules = ManagerRules(policy: policy, accepted: "brew,npm", blocked: "npm")
        #expect(rules["npm"] == .block)
        #expect(!rules.uses("npm"))
        #expect(!covers(rules.selection, "npm"))
        #expect(covers(rules.selection, "brew"))
    }

    @Test func rulesOfSeveralManagers() {
        let rules = ManagerRules(policy: .acceptAll, accepted: "brew", blocked: "gem,npm")
        #expect(rules.ruled == ["brew", "gem", "npm"])
        let accepted = rules.setting(["brew", "npm"], to: .accept)
        #expect(ManagerRules.list(of: accepted.accepted) == "brew,npm")
        // A manager that the call does not name keeps its rule.
        #expect(ManagerRules.list(of: accepted.blocked) == "gem")
        #expect(accepted.setting(["brew", "gem", "npm"], to: .followPolicy) == ManagerRules(policy: .acceptAll))
    }

    /// `0.4.0` flipped the policy for each manager of `managerExceptions`: the
    /// rules made from them cover the same managers.
    @Test(arguments: [
        (ManagerPolicy.acceptAll, "", ManagerSelection.all),
        (.acceptAll, "cpan,gem", .block(["cpan", "gem"])),
        (.blockAll, "", .allow([])),
        (.blockAll, "brew,npm", .allow(["brew", "npm"])),
    ])
    func managerExceptionsBecomeRules(policy: ManagerPolicy, exceptions: String, selection: ManagerSelection) {
        #expect(ManagerRules(policy: policy, exceptions: exceptions).selection == selection)
    }

    @Test func noManagerSelected() {
        func failure(_ stderr: String) -> MPMServiceError {
            .commandFailed(arguments: ["--no-brew", "outdated"], exitCode: 2, stderr: stderr)
        }
        // What mpm `8.4.0` prints when its selectors drop each manager.
        #expect(failure("critical: No manager selected.").isNoManagerSelected)
        #expect(!failure("Error: No such option: --no-kiwi").isNoManagerSelected)
        #expect(!MPMServiceError.emptyOutput.isNoManagerSelected)
    }

    @Test func cooldownPolicyFlags() {
        #expect(CooldownPolicy.bestEffort.flags == ["--cooldown", "best-effort"])
        #expect(CooldownPolicy.enforce.flags == ["--cooldown", "enforce"])
        #expect(CooldownPolicy.off.flags == ["--cooldown", "off"])
        // The configuration of mpm decides when the app passes no keyword.
        #expect(CooldownPolicy.configuration.flags == [])
        #expect(
            MPMService.displayCommand(CooldownPolicy.bestEffort.flags + ["--no-color", "--brew", "upgrade", "git"])
                == "mpm --cooldown best-effort --brew upgrade git"
        )
    }

    @Test func changeReportDecoding() throws {
        let payload = """
            {
              "npm": {"id": "npm", "name": "Node npm", "errors": [], "packages": [
                {"id": "typescript", "name": "typescript", "from_version": "5.9.2",
                 "to_version": "5.9.3", "status": "upgraded", "released": null, "eligible": null}
              ]},
              "brew": {"id": "brew", "name": "Homebrew Formulae", "errors": ["Error: git is locked"], "packages": [
                {"id": "git", "name": null, "from_version": "2.51.2", "to_version": "2.52.0",
                 "status": "cooldown", "released": "2026-12-05T10:00:00Z", "eligible": "2026-12-12T10:00:00Z"}
              ]}
            }
            """
        let report = try #require(ChangeReport.decode(Data(payload.utf8)))
        // Managers sort by ID, so brew comes first.
        #expect(report.changes.map(\.id) == ["brew/git", "npm/typescript"])
        #expect(report.changes[0].displayName == "git")
        #expect(report.changes[0].status == "cooldown")
        #expect(report.changes[1].fromVersion == "5.9.2")
        #expect(report.errors == ["brew: Error: git is locked"])
        // An output that holds no report, like the table of an older mpm.
        #expect(ChangeReport.decode(Data("Package ID | Name".utf8)) == nil)
    }

    @Test func configurationFileFromTheDebugLog() {
        let folder = "/Users/alice/Library/Application Support/mpm"
        let found = MPMConfiguration.parse(
            debugLog: """
                debug: Load configuration matching \(folder)/{*.toml,*.yaml,pyproject.toml}
                debug: Found candidate: \(folder)/config.toml
                debug: Parsing \(folder)/config.toml with TOML
                """)
        #expect(found.file == URL(fileURLWithPath: "\(folder)/config.toml"))
        #expect(found.searchFolder == URL(fileURLWithPath: folder, isDirectory: true))

        let missing = MPMConfiguration.parse(
            debugLog: """
                debug: Load configuration matching \(folder)/{*.toml,*.yaml,pyproject.toml}
                debug: No configuration file found.
                """)
        #expect(missing.file == nil)
        #expect(missing.searchFolder == URL(fileURLWithPath: folder, isDirectory: true))
    }

    @Test(arguments: [
        ("7.6.1", false),
        ("8", true),
        ("8.0.0", true),
        ("8.3.1", true),
        ("10.0", true),
        // An mpm that has not answered: an upgrade never drops the cooldown of the
        // Settings with no word of it.
        (nil, true),
    ])
    func cooldownKeywordsNeedMPM8(version: String?, accepted: Bool) {
        #expect(MPMService.supportsCooldownKeywords(version: version) == accepted)
    }

    @Test func displayCommandHidesInternalFlags() {
        #expect(
            MPMService.displayCommand(["--no-color", "--brew", "upgrade", "git"])
                == "mpm --brew upgrade git"
        )
    }
}
