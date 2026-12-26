import Foundation

/// A pattern as a user wrote it, before anyone read it
public struct PatternSetting: Sendable, Equatable {
    public enum Source: Sendable, Equatable {
        case commandLine
        /// The path of a `.files`
        case file(String)
    }

    public let text: String
    public let source: Source

    public init(_ text: String, from source: Source) {
        self.text = text
        self.source = source
    }
}

/// Why a command can't use the pattern for a kind of file. The command stops then: without the
/// pattern, every file would get a wrong name.
public enum PatternSettingError: Error, Sendable, Equatable, LocalizedError {
    case invalid(MediaKind, PatternSetting.Source, PathPatternError)
    /// A pattern leads from a file's tags to its path, and nothing leads back
    case inTwoWaySync(MediaKind, PatternSetting.Source)

    public var errorDescription: String? {
        switch self {
            case .invalid(let kind, let source, let error):
                "\(source.name(of: kind)) is not a valid pattern: \(error.localizedDescription)"
            case .inTwoWaySync(let kind, let source):
                "\(source.name(of: kind)) names files in one direction only, and two-way sync"
                    + " needs both. Turn off one of them with --no-patterns or --no-two-way"
        }
    }
}

extension PatternSetting.Source {
    fileprivate func name(of kind: MediaKind) -> String {
        switch self {
            case .commandLine: "--\(kind.rawValue)-path"
            case .file(let path): "\(kind.settingName) in \(path)"
        }
    }
}

extension MediaKind {
    /// The key for the kind's pattern in a `.files`
    var settingName: String { "\(rawValue)Path" }

    /// The kind that a key in a `.files` sets the pattern of. A kind has no key until some
    /// format of it can be read, as its pattern would then name no file and say nothing.
    init?(settingName: String) {
        guard
            let kind = Self.allCases.first(where: {
                $0.settingName == settingName && !$0.fileExtensions.isEmpty
            })
        else {
            return nil
        }
        self = kind
    }
}

extension PathPatterns {
    /// Reads the patterns of a run
    /// - Parameter twoWay: Whether they are for a two-way sync, which can use none
    public static func parse(_ settings: [MediaKind: PatternSetting], twoWay: Bool = false)
        -> Result<PathPatterns, PatternSettingError>
    {
        MediaKind.allCases.reduce(.success(PathPatterns())) { patterns, kind in
            guard let setting = settings[kind] else {
                return patterns
            }
            return patterns.flatMap { patterns in
                PathPattern.parse(setting.text, for: kind)
                    .mapError { .invalid(kind, setting.source, $0) }
                    .flatMap { pattern in
                        guard !twoWay else {
                            return .failure(.inTwoWaySync(kind, setting.source))
                        }
                        var patterns = patterns
                        patterns[kind] = pattern
                        return .success(patterns)
                    }
            }
        }
    }
}
