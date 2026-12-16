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

    /// A query, the packages it shows, then the managers it shows with their
    /// errors.
    private static let searches: [(String, [String], [String])] = [
        // Packages, by their name or their ID.
        ("apple", ["brew/apple", "brew/pineapple", "mas/5678"], []),
        ("APPLE", ["brew/apple", "brew/pineapple", "mas/5678"], []),
        ("creme", ["mas/1234"], []),
        ("1234", ["mas/1234"], []),
        ("pie  apple", ["mas/5678"], []),
        ("apple cherry", [], []),
        ("plum", [], []),
        // Managers, by their ID or their name: whole, errors included.
        ("brew", ["brew/apple", "brew/pineapple", "brew/cherry"], []),
        ("mac store", ["mas/1234", "mas/5678"], ["mas"]),
        ("npm", [], ["npm"]),
        // A manager and a package: the package alone, without the errors.
        ("homebrew cherry", ["brew/cherry"], []),
        ("store pie", ["mas/5678"], []),
        // No word: every manager, whole.
        ("", ["brew/apple", "brew/pineapple", "brew/cherry", "mas/1234", "mas/5678"], ["mas", "npm"]),
        (" ", ["brew/apple", "brew/pineapple", "brew/cherry", "mas/1234", "mas/5678"], ["mas", "npm"]),
    ]

    @Test(arguments: ModelsTests.searches)
    func managersMatchingQuery(query: String, packages: [String], withErrors: [String]) {
        let managers = Self.pantry.managers(matching: query)
        #expect(managers.flatMap { manager in manager.packages.map { "\(manager.id)/\($0.id)" } } == packages)
        #expect(managers.filter { !$0.errors.isEmpty }.map(\.id) == withErrors)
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
        let found = MPMConfiguration.parse(debugLog: """
        debug: Load configuration matching \(folder)/{*.toml,*.yaml,pyproject.toml}
        debug: Found candidate: \(folder)/config.toml
        debug: Parsing \(folder)/config.toml with TOML
        """)
        #expect(found.file == URL(fileURLWithPath: "\(folder)/config.toml"))
        #expect(found.searchFolder == URL(fileURLWithPath: folder, isDirectory: true))

        let missing = MPMConfiguration.parse(debugLog: """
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
    ])
    func cooldownKeywordsNeedMPM8(version: String, accepted: Bool) {
        #expect(MPMService.supportsCooldownKeywords(version: version) == accepted)
    }

    @Test func displayCommandHidesInternalFlags() {
        #expect(
            MPMService.displayCommand(["--no-color", "--brew", "upgrade", "git"])
                == "mpm --brew upgrade git"
        )
    }
}
