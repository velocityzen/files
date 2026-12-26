import Foundation

/// Configuration loaded from .files configuration files
public struct Config: Sendable, CustomStringConvertible {
    public var matchPrecision: Double?
    public var sizeTolerance: Double?
    public var concurrentReads: Int?
    public var recursive: Bool?
    public var deletions: Bool?
    public var showMoreRight: Bool?
    public var dryRun: Bool?
    public var verbose: Bool?
    public var format: String?
    public var twoWay: Bool?
    public var conflictResolution: String?
    public var noIgnore: Bool?

    /// Where the files of each kind go in the right directory, by their tags. These come only
    /// from the right `.files`.
    public var patterns: [MediaKind: PatternSetting] = [:]

    /// Paths of .files that were successfully loaded
    public var loadedFiles: [String] = []

    /// Whether any configuration was loaded from files
    public var hasLoadedFiles: Bool { !loadedFiles.isEmpty }

    /// Settings dropped from the left .files, as "key = value"
    public var ignoredSettings: [(file: String, setting: String)] = []

    /// What stops a command, apart from wrong patterns, which `PathPatterns.parse` finds
    public var errors: [SettingError] = []

    /// The lines that set nothing
    public var warnings: [SettingError] = []

    public var description: String {
        var lines: [String] = []
        if let v = matchPrecision { lines.append("  matchPrecision = \(v)") }
        if let v = sizeTolerance { lines.append("  sizeTolerance = \(v)") }
        if let v = concurrentReads { lines.append("  concurrentReads = \(v)") }
        if let v = recursive { lines.append("  recursive = \(v)") }
        if let v = deletions { lines.append("  deletions = \(v)") }
        if let v = showMoreRight { lines.append("  showMoreRight = \(v)") }
        if let v = dryRun { lines.append("  dryRun = \(v)") }
        if let v = verbose { lines.append("  verbose = \(v)") }
        if let v = format { lines.append("  format = \(v)") }
        if let v = twoWay { lines.append("  twoWay = \(v)") }
        if let v = conflictResolution { lines.append("  conflictResolution = \(v)") }
        if let v = noIgnore { lines.append("  noIgnore = \(v)") }
        lines += patternLines.map { "  \($0)" }
        return lines.joined(separator: "\n")
    }

    /// Each pattern as "key = value", as the user wrote it
    private var patternLines: [String] {
        MediaKind.allCases.compactMap { kind in
            patterns[kind].map { "\(kind.settingName) = \($0.text)" }
        }
    }

    /// Creates an empty Config instance with no values set
    public init() {}

    /// Loads config from .files in both left and right directories
    /// Right directory values override left directory values
    /// Within one file, a key's last value that parses wins: a value that doesn't parse
    /// sets nothing, so a misspelled `dryRun = ture` after `dryRun = true` keeps the preview.
    /// Such a line is in `warnings`. A line that looks like a pattern and is none is in
    /// `errors`, and so is a right .files that can't be read.
    /// A pattern is not read here. Its last value is kept as it is, also a wrong one, for
    /// `PathPatterns.parse` to refuse.
    ///
    /// Patterns in the left .files are always dropped and reported in `ignoredSettings`: a
    /// folder that files are copied from can't choose where they go.
    /// - Parameter trustLeft: When false, settings that can delete or overwrite files
    ///   (matchPrecision, deletions, twoWay, conflictResolution, noIgnore) are dropped from
    ///   the left .files and reported in `ignoredSettings`. A loose fuzzy match pairs files
    ///   of different names, and a sync then writes one over the other, so matchPrecision is
    ///   one of them. Pass false when left is a sync source.
    public static func load(
        leftPath: String,
        rightPath: String,
        trustLeft: Bool = true
    ) async -> Config {
        let filePaths = [
            URL(fileURLWithPath: leftPath)
                .appendingPathComponent(".files")
                .path(percentEncoded: false),
            URL(fileURLWithPath: rightPath)
                .appendingPathComponent(".files")
                .path(percentEncoded: false),
        ]

        let configs = await withTaskGroup(of: (Int, String, Config?).self) { group in
            for (index, path) in filePaths.enumerated() {
                group.addTask {
                    let config = await read(path)
                    return (index, path, config)
                }
            }

            var results: [(Int, String, Config?)] = []
            for await result in group {
                results.append(result)
            }
            return results
        }

        let sortedConfigs = configs.sorted { $0.0 < $1.0 }
        var merged = Config()
        for (index, path, config) in sortedConfigs {
            if var config {
                if index == 0 {
                    let removed =
                        (trustLeft ? [] : config.removeDestructiveSettings())
                        + config.removePatterns()
                    // It can't choose where files go, so nothing in it is a reason to stop
                    config.warnings = (config.errors + config.warnings).sortedByLine()
                    config.errors = []
                    merged.ignoredSettings += removed.map { (file: path, setting: $0) }
                }
                merged = merged.merged(with: config)
                merged.loadedFiles += config.loadedFiles
                merged.errors += config.errors
                merged.warnings += config.warnings
            }
        }

        return merged
    }

    /// Clears settings that can delete or overwrite files and returns them as "key = value"
    private mutating func removeDestructiveSettings() -> [String] {
        var removed: [String] = []
        if let v = matchPrecision {
            removed.append("matchPrecision = \(v)")
            matchPrecision = nil
        }
        if let v = deletions {
            removed.append("deletions = \(v)")
            deletions = nil
        }
        if let v = twoWay {
            removed.append("twoWay = \(v)")
            twoWay = nil
        }
        if let v = conflictResolution {
            removed.append("conflictResolution = \(v)")
            conflictResolution = nil
        }
        if let v = noIgnore {
            removed.append("noIgnore = \(v)")
            noIgnore = nil
        }
        return removed
    }

    /// Clears the patterns and returns them as "key = value"
    private mutating func removePatterns() -> [String] {
        defer { patterns = [:] }
        return patternLines
    }

    /// Merges this config with another, where the other's non-nil values take precedence
    public func merged(with other: Config) -> Config {
        var result = self
        if let v = other.matchPrecision { result.matchPrecision = v }
        if let v = other.sizeTolerance { result.sizeTolerance = v }
        if let v = other.concurrentReads { result.concurrentReads = v }
        if let v = other.recursive { result.recursive = v }
        if let v = other.deletions { result.deletions = v }
        if let v = other.showMoreRight { result.showMoreRight = v }
        if let v = other.dryRun { result.dryRun = v }
        if let v = other.verbose { result.verbose = v }
        if let v = other.format { result.format = v }
        if let v = other.twoWay { result.twoWay = v }
        if let v = other.conflictResolution { result.conflictResolution = v }
        if let v = other.noIgnore { result.noIgnore = v }
        result.patterns.merge(other.patterns) { _, other in other }
        return result
    }

    /// The names `format` takes, as the commands' `--format` does
    static let formats = ["text", "json", "summary"]

    /// The names `conflictResolution` takes, as `--conflict-resolution` does
    static let conflictResolutions = [
        "newest", "source", "destination", "left", "right", "skip",
    ]
}
