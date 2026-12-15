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

    /// Paths of .files that were successfully loaded
    public var loadedFiles: [String] = []

    /// Whether any configuration was loaded from files
    public var hasLoadedFiles: Bool { !loadedFiles.isEmpty }

    /// Settings dropped from an untrusted left .files, as "key = value"
    public var ignoredSettings: [(file: String, setting: String)] = []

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
        return lines.joined(separator: "\n")
    }

    /// Creates an empty Config instance with no values set
    public init() {}

    /// Loads config from .files in both left and right directories
    /// Right directory values override left directory values
    /// - Parameter trustLeft: When false, settings that can delete or overwrite files
    ///   (matchPrecision, deletions, twoWay, conflictResolution, noIgnore) are dropped from
    ///   the left .files. A loose fuzzy match pairs files of different names, and a sync
    ///   then writes one over the other, so matchPrecision is one of them.
    ///   and reported in `ignoredSettings`. Pass false when left is a sync source.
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
                    let config = await loadFromFile(path)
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
                if index == 0 && !trustLeft {
                    for setting in config.removeDestructiveSettings() {
                        merged.ignoredSettings.append((file: path, setting: setting))
                    }
                }
                merged = merged.merged(with: config)
                merged.loadedFiles.append(path)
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
        return result
    }

    /// Parses a .files configuration file
    @concurrent
    private static func loadFromFile(_ path: String) async -> Config? {
        await Task.detached {
            guard var content = try? String(contentsOfFile: path, encoding: .utf8) else {
                return nil
            }
            // Foundation keeps a byte order mark on some platforms
            if content.hasPrefix("\u{FEFF}") {
                content.removeFirst()
            }

            var config = Config()

            for line in content.components(separatedBy: .newlines) {
                // A comment starts at `#`, also after a value. No value holds a `#`.
                let trimmed = line.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces)

                guard !trimmed.isEmpty else {
                    continue
                }

                let parts = trimmed.split(separator: "=", maxSplits: 1)
                guard parts.count == 2 else {
                    continue
                }

                let key = parts[0].trimmingCharacters(in: .whitespaces)
                let value = parts[1].trimmingCharacters(in: .whitespaces)

                switch key {
                    case "matchPrecision":
                        config.matchPrecision = Double(value).flatMap { (0...1).contains($0) ? $0 : nil }
                    case "sizeTolerance":
                        config.sizeTolerance = Double(value).flatMap { (0...1).contains($0) ? $0 : nil }
                    case "concurrentReads":
                        config.concurrentReads = Int(value).flatMap { $0 >= 1 ? $0 : nil }
                    case "recursive":
                        config.recursive = parseBool(value)
                    case "deletions":
                        config.deletions = parseBool(value)
                    case "showMoreRight":
                        config.showMoreRight = parseBool(value)
                    case "dryRun":
                        config.dryRun = parseBool(value)
                    case "verbose":
                        config.verbose = parseBool(value)
                    case "format":
                        config.format = value
                    case "twoWay":
                        config.twoWay = parseBool(value)
                    case "conflictResolution":
                        config.conflictResolution = value
                    case "noIgnore":
                        config.noIgnore = parseBool(value)
                    default:
                        break
                }
            }

            return config
        }.value
    }

    private static func parseBool(_ value: String) -> Bool? {
        switch value.lowercased() {
            case "true", "yes", "1": return true
            case "false", "no", "0": return false
            default: return nil
        }
    }
}
