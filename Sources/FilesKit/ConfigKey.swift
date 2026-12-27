/// The name of a setting in a `.files` file.
public enum ConfigKey: String, CaseIterable, Sendable {
    /// The minimum similarity of two file names that match.
    case matchPrecision
    /// The maximum difference in size between two files with similar names.
    case sizeTolerance
    /// The maximum number of files to read at the same time.
    case concurrentReads
    /// Includes subdirectories.
    case recursive
    /// Deletes files that exist only on the right side.
    case deletions
    /// Also shows files that exist only on the right side.
    case showMoreRight
    /// Shows the operations and changes nothing.
    case dryRun
    /// Prints more details.
    case verbose
    /// The output format.
    case format
    /// Syncs changes in both directions.
    case twoWay
    /// The rule for files that differ on both sides.
    case conflictResolution
    /// Ignores all `.filesignore` files.
    case noIgnore
    /// The path pattern for images.
    case imagePath
    /// The path pattern for music.
    case musicPath
    /// The path pattern for videos.
    case videoPath

    /// A short text that describes the valid values, such as `true or false`.
    public var valueDescription: String {
        switch self {
            case .matchPrecision, .sizeTolerance: "a number from 0.0 to 1.0"
            case .concurrentReads: "a whole number, 1 or more"
            case .recursive, .deletions, .showMoreRight, .dryRun, .verbose, .twoWay, .noIgnore:
                "true or false"
            case .format: Self.list(Config.formats)
            case .conflictResolution: Self.list(Config.conflictResolutions)
            case .imagePath, .musicPath, .videoPath: "a pattern"
        }
    }

    /// The kind of media whose pattern this setting contains, or `nil` for other settings.
    var patternKind: MediaKind? {
        MediaKind.allCases.first { $0.settingName == rawValue }
    }

    /// Joins names to a text such as `text, json or summary`.
    private static func list(_ names: [String]) -> String {
        names.dropLast().joined(separator: ", ") + " or " + names.suffix(1).joined()
    }
}

extension MediaKind {
    /// The name of the setting for the path pattern of this kind, such as `musicPath`.
    public var settingName: String { "\(rawValue)Path" }
}
