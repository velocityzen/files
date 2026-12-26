/// The settings that a `.files` can have, by their keys
public enum ConfigKey: String, CaseIterable, Sendable {
    case matchPrecision
    case sizeTolerance
    case concurrentReads
    case recursive
    case deletions
    case showMoreRight
    case dryRun
    case verbose
    case format
    case twoWay
    case conflictResolution
    case noIgnore
    case imagePath
    case musicPath
    case videoPath

    /// What goes after the `=`
    public var allowed: String {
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

    /// The kind of files that the key sets the pattern of
    var patternKind: MediaKind? {
        MediaKind.allCases.first { $0.settingName == rawValue }
    }

    /// "text, json or summary"
    private static func list(_ names: [String]) -> String {
        names.dropLast().joined(separator: ", ") + " or " + names.suffix(1).joined()
    }
}

extension MediaKind {
    /// The key for the kind's pattern in a `.files`
    public var settingName: String { "\(rawValue)Path" }
}
