import Foundation

/// The settings from the `.files` files of two directories.
///
/// A `.files` file has one setting on each line, such as `dryRun = true`. A `#` starts a comment.
/// See ``ConfigKey`` for all settings.
///
/// ```swift
/// let config = await Config.load(leftPath: "Camera", rightPath: "Photos", trustLeft: false)
/// let precision = config.matchPrecision ?? 1.0
/// ```
///
/// A setting is `nil` if no file contains it, so that the caller can use its own default.
public struct Config: Sendable, CustomStringConvertible {
    /// The minimum similarity of two file names that match, from 0.0 to 1.0.
    ///
    /// With 1.0, only equal names match.
    public var matchPrecision: Double?
    /// The maximum difference in size between two files with similar names, from 0.0 to 1.0.
    ///
    /// The value is a part of the size of the smaller file. For example, 0.1 accepts a difference
    /// of 10 percent. With 0.0, the content of the files must be equal.
    public var sizeTolerance: Double?
    /// The maximum number of files to read at the same time.
    public var concurrentReads: Int?
    /// A Boolean value that indicates whether to include subdirectories.
    public var recursive: Bool?
    /// A Boolean value that indicates whether to delete files that exist only on the right side.
    public var deletions: Bool?
    /// A Boolean value that indicates whether to also show files that exist only on the right side.
    ///
    /// This includes only files in folders that have files but no subfolders on the left side.
    public var showMoreRight: Bool?
    /// A Boolean value that indicates whether to show the operations and change nothing.
    public var dryRun: Bool?
    /// A Boolean value that indicates whether to print more details.
    public var verbose: Bool?
    /// The output format: `text`, `json` or `summary`.
    public var format: String?
    /// A Boolean value that indicates whether to sync changes in both directions.
    public var twoWay: Bool?
    /// The name of the rule for files that differ on both sides, such as `newest`.
    public var conflictResolution: String?
    /// A Boolean value that indicates whether to ignore all `.filesignore` files.
    public var noIgnore: Bool?

    /// The path patterns for the right directory, by the kind of media.
    ///
    /// ``load(leftPath:rightPath:trustLeft:)`` reads patterns only from the right directory.
    public var patterns: [MediaKind: PatternSetting] = [:]

    /// The paths of the `.files` files that were read.
    public var loadedFiles: [String] = []

    /// A Boolean value that indicates whether at least one `.files` file was read.
    public var hasLoadedFiles: Bool { !loadedFiles.isEmpty }

    /// The settings from the left directory that were not used, each as `key = value`.
    public var ignoredSettings: [(file: String, setting: String)] = []

    /// The errors for which a command must stop.
    ///
    /// Patterns that are not valid are not in this array. `PathPatterns` finds them when it parses
    /// the patterns.
    public var errors: [SettingError] = []

    /// The lines that have no effect, such as a line with an unknown setting.
    public var warnings: [SettingError] = []

    /// The settings that are not `nil`, one on each line.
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

    /// The patterns, each as `key = value`, with the text that the user wrote.
    private var patternLines: [String] {
        MediaKind.allCases.compactMap { kind in
            patterns[kind].map { "\(kind.settingName) = \($0.text)" }
        }
    }

    /// Creates a configuration without any settings.
    public init() {}

    /// Loads the settings from the `.files` files of two directories.
    ///
    /// If both directories have a value for a setting, the value from the right directory applies.
    /// If one file has several values for a setting, the last valid value applies. A value that is
    /// not valid changes nothing and is in ``warnings``. For example, `dryRun = ture` after
    /// `dryRun = true` does not turn off the preview.
    ///
    /// ``errors`` contains the lines that look like a pattern but are not valid settings. It also
    /// contains an error if the file in the right directory cannot be read.
    ///
    /// Patterns decide where files go, so this function does not use the patterns of the left
    /// directory. It reports them in ``ignoredSettings``. It also does not parse the patterns of
    /// the right directory.
    ///
    /// - Parameters:
    ///   - leftPath: The path of the left directory.
    ///   - rightPath: The path of the right directory.
    ///   - trustLeft: Pass `false` if the left directory is the source of a sync. The left file
    ///     then cannot change the settings that can cause the loss of files: ``matchPrecision``,
    ///     ``sizeTolerance``, ``deletions``, ``twoWay``, ``conflictResolution`` and ``noIgnore``.
    ///     This function reports them in ``ignoredSettings``.
    /// - Returns: The settings of both directories.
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
                    let config = await read(from: path)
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
                    // The left file cannot decide where files go, so its errors are only warnings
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

    /// Removes the settings that can cause the loss of files.
    ///
    /// The match precision is one of them. With a low value, files with different names match, and
    /// a sync writes one over the other. The size tolerance is another one. With a high value, a
    /// changed file with a similar name counts as the same, and a sync does not copy it.
    ///
    /// - Returns: The removed settings, each as `key = value`.
    private mutating func removeDestructiveSettings() -> [String] {
        var removed: [String] = []
        if let v = matchPrecision {
            removed.append("matchPrecision = \(v)")
            matchPrecision = nil
        }
        if let v = sizeTolerance {
            removed.append("sizeTolerance = \(v)")
            sizeTolerance = nil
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

    /// Removes the patterns and returns them, each as `key = value`.
    private mutating func removePatterns() -> [String] {
        defer { patterns = [:] }
        return patternLines
    }

    /// Returns a combination of this configuration and another one.
    ///
    /// This combines only the settings and the patterns. The files, errors and warnings of `other`
    /// are not in the result.
    ///
    /// - Parameter other: The configuration whose values replace the values of this one.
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

    /// The valid values of ``format``. They are the same as for the option `--format`.
    static let formats = ["text", "json", "summary"]

    /// The valid values of ``conflictResolution``.
    ///
    /// They are the same as for the option `--conflict-resolution`.
    static let conflictResolutions = [
        "newest", "source", "destination", "left", "right", "skip",
    ]
}
