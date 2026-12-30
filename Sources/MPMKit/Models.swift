import Foundation

/// One outdated package as reported by `mpm outdated`.
public struct OutdatedPackage: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    /// `null` in mpm's output when the manager knows the package by its id
    /// alone, like `brew` and `cask` do for every package.
    public let name: String?
    /// `null` in mpm's output when the installed version cannot be determined.
    public let installedVersion: String?
    public let latestVersion: String

    public init(id: String, name: String?, installedVersion: String?, latestVersion: String) {
        self.id = id
        self.name = name
        self.installedVersion = installedVersion
        self.latestVersion = latestVersion
    }

    /// Mirrors the plugin's `name or id` fallback.
    public var displayName: String {
        guard let name, !name.isEmpty else {
            return id
        }
        return name
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case installedVersion = "installed_version"
        case latestVersion = "latest_version"
        case name
    }
}

/// One manager section of an `mpm outdated` report.
public struct ManagerOutdated: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let packages: [OutdatedPackage]
    public let errors: [String]

    public init(id: String, name: String, packages: [OutdatedPackage], errors: [String]) {
        self.id = id
        self.name = name
        self.packages = packages
        self.errors = errors
    }
}

/// A full `mpm outdated` run, timestamped for cache freshness decisions.
public struct OutdatedSnapshot: Codable, Equatable, Sendable {
    public let generatedAt: Date
    /// Sorted by manager id for stable rendering.
    public let managers: [ManagerOutdated]

    public init(generatedAt: Date = Date(), managers: [ManagerOutdated]) {
        self.generatedAt = generatedAt
        self.managers = managers.sorted { $0.id < $1.id }
    }

    public var totalOutdated: Int {
        managers.reduce(0) { $0 + $1.packages.count }
    }

    public var totalErrors: Int {
        managers.reduce(0) { $0 + $1.errors.count }
    }

    /// Managers worth a section in the UI: at least one package or error.
    public var activeManagers: [ManagerOutdated] {
        managers.filter { !$0.packages.isEmpty || !$0.errors.isEmpty }
    }

    /// The managers that a search shows, each with its matching packages only.
    ///
    /// A package matches when each word of the query appears in its name, its
    /// ID, or the ID or the name of its manager, whatever the case and the
    /// diacritics. An error matches no query, so the errors go, and so does
    /// each manager left without a package.
    public func managers(matching query: String) -> [ManagerOutdated] {
        let words = query.split(whereSeparator: \.isWhitespace)
        return managers.compactMap { manager in
            let packages = manager.packages.filter { package in
                words.allSatisfy { word in
                    manager.id.localizedStandardContains(word)
                        || manager.name.localizedStandardContains(word)
                        || package.displayName.localizedStandardContains(word)
                        || package.id.localizedStandardContains(word)
                }
            }
            guard !packages.isEmpty else {
                return nil
            }
            return ManagerOutdated(id: manager.id, name: manager.name, packages: packages, errors: [])
        }
    }

    /// Decodes the top-level `mpm --table-format json outdated` payload, a
    /// dictionary keyed by manager id.
    public static func decode(_ data: Data, generatedAt: Date = Date()) throws -> OutdatedSnapshot {
        let raw = try JSONDecoder().decode([String: ManagerOutdated].self, from: data)
        return OutdatedSnapshot(generatedAt: generatedAt, managers: Array(raw.values))
    }
}

/// One manager as reported by `mpm managers`.
public struct ManagerInfo: Codable, Equatable, Hashable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let supported: Bool
    public let cliPath: String?
    public let executable: Bool
    public let version: String?
    public let fresh: Bool
    public let available: Bool
    public let errors: [String]

    public init(
        id: String,
        name: String,
        supported: Bool,
        cliPath: String?,
        executable: Bool,
        version: String?,
        fresh: Bool,
        available: Bool,
        errors: [String]
    ) {
        self.id = id
        self.name = name
        self.supported = supported
        self.cliPath = cliPath
        self.executable = executable
        self.version = version
        self.fresh = fresh
        self.available = available
        self.errors = errors
    }

    private enum CodingKeys: String, CodingKey {
        case available
        case cliPath = "cli_path"
        case errors
        case executable
        case fresh
        case id
        case name
        case supported
        case version
    }

    /// Decodes the top-level `mpm --table-format json managers` payload, a
    /// dictionary keyed by manager id, sorted by id.
    public static func decodeInventory(_ data: Data) throws -> [ManagerInfo] {
        let raw = try JSONDecoder().decode([String: ManagerInfo].self, from: data)
        return raw.values.sorted { $0.id < $1.id }
    }

    /// The managers that the Settings list: each one that mpm finds, then each
    /// one of `ruled` that it does not find, which shows for its rule alone.
    ///
    /// The inventory can lack a manager with a rule: a user wrote its ID with
    /// `defaults`, or a later mpm dropped it. Its selector then fails each
    /// check, so it takes a row too, under its ID.
    public static func listed(in inventory: [ManagerInfo], ruled: Set<String>) -> [ManagerInfo] {
        let unknown = ruled.subtracting(inventory.map(\.id)).map { id in
            ManagerInfo(
                id: id, name: id, supported: false, cliPath: nil, executable: false, version: nil, fresh: false,
                available: false, errors: []
            )
        }
        let missing = inventory.filter { !$0.available && ruled.contains($0.id) }
        return inventory.filter(\.available) + (missing + unknown).sorted { $0.id < $1.id }
    }
}

/// What an mpm command changed, as its `--table-format json` report lists it.
public struct ChangeReport: Equatable, Sendable {
    /// One package the command touched, or left outdated.
    public struct Change: Equatable, Sendable, Identifiable {
        public let managerID: String
        public let packageID: String
        public let name: String?
        public let fromVersion: String?
        public let toVersion: String?
        /// The outcome word of mpm: `upgraded`, `downgraded`, `installed`,
        /// `removed`, `cooldown`, `no password`, `still outdated`, or another
        /// one a later mpm adds.
        public let status: String

        public var id: String {
            "\(managerID)/\(packageID)"
        }

        /// Mirrors the plugin's `name or id` fallback.
        public var displayName: String {
            guard let name, !name.isEmpty else {
                return packageID
            }
            return name
        }
    }

    /// The changes, by manager ID then in the order mpm lists them.
    public let changes: [Change]
    /// The errors the managers reported, prefixed by their manager ID.
    public let errors: [String]

    private struct ManagerPayload: Decodable {
        let packages: [Row]
        let errors: [String]?
    }

    private struct Row: Decodable {
        let id: String
        let name: String?
        let fromVersion: String?
        let toVersion: String?
        let status: String
    }

    /// Decodes the report mpm prints on standard output, `nil` when the output
    /// holds none, as from an mpm too old to serialize it.
    public static func decode(_ data: Data) -> ChangeReport? {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let payload = try? decoder.decode([String: ManagerPayload].self, from: data) else {
            return nil
        }
        var changes: [Change] = []
        var errors: [String] = []
        for managerID in payload.keys.sorted() {
            let manager = payload[managerID]!
            changes += manager.packages.map {
                Change(
                    managerID: managerID,
                    packageID: $0.id,
                    name: $0.name,
                    fromVersion: $0.fromVersion,
                    toVersion: $0.toVersion,
                    status: $0.status
                )
            }
            errors += (manager.errors ?? []).map { "\(managerID): \($0)" }
        }
        return ChangeReport(changes: changes, errors: errors)
    }
}

/// The configuration file that mpm reads, as its debug log reports it.
public struct MPMConfiguration: Equatable, Sendable {
    /// The file mpm loads, or `nil` when it finds none.
    public let file: URL?
    /// The folder where mpm looks for a file.
    public let searchFolder: URL?

    public init(file: URL?, searchFolder: URL?) {
        self.file = file
        self.searchFolder = searchFolder
    }

    /// Reads the debug log of an mpm call that loads the configuration.
    ///
    /// `Load configuration matching <folder>/{*.toml,…}` names the search, and
    /// `Parsing <file> with TOML` the file it loads. Without a file, mpm logs
    /// `No configuration file found.` instead of the second line.
    public static func parse(debugLog: String) -> MPMConfiguration {
        var file: URL?
        var searchFolder: URL?
        for line in debugLog.split(whereSeparator: \.isNewline) {
            if let start = line.range(of: "Load configuration matching /") {
                let pattern = line[line.index(before: start.upperBound)...]
                if let slash = pattern.lastIndex(of: "/") {
                    searchFolder = URL(fileURLWithPath: String(pattern[..<slash]), isDirectory: true)
                }
            } else if let start = line.range(of: "Parsing /"),
                let end = line.range(of: " with ", options: .backwards),
                start.upperBound <= end.lowerBound
            {
                file = URL(fileURLWithPath: String(line[line.index(before: start.upperBound)..<end.lowerBound]))
            }
        }
        return MPMConfiguration(file: file, searchFolder: searchFolder)
    }
}
