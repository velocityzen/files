import FP

/// The text of a pattern that is not parsed yet, and the place where the user wrote it.
///
/// Use ``PathPatterns/parse(_:twoWay:)`` to parse the settings. The source makes it possible to say
/// in an error message where the wrong pattern is.
public struct PatternSetting: Sendable, Equatable {
    /// The text of the pattern, as the user wrote it.
    public let text: String
    /// The place where the user wrote the pattern.
    public let source: SettingSource

    /// Creates a pattern setting.
    ///
    /// - Parameters:
    ///   - text: The text of the pattern.
    ///   - source: The place where the user wrote the pattern.
    public init(_ text: String, from source: SettingSource) {
        self.text = text
        self.source = source
    }
}

extension PathPatterns {
    /// Parses the pattern settings of a comparison or a sync.
    ///
    /// - Parameters:
    ///   - settings: The text of the pattern for each kind of file.
    ///   - twoWay: Pass `true` for a two-way sync. It cannot use patterns, so each pattern is an
    ///     error.
    /// - Returns: The patterns, or the errors in all settings.
    public static func parse(_ settings: [MediaKind: PatternSetting], twoWay: Bool = false)
        -> Result<PathPatterns, SettingErrors>
    {
        let (patterns, errors) = MediaKind.allCases
            .compactMap { kind in
                settings[kind].map { setting in parse(setting, for: kind, twoWay: twoWay) }
            }
            .separate()
        return errors.isEmpty
            ? .success(PathPatterns(patterns)) : .failure(SettingErrors(errors))
    }

    /// Parses the pattern setting of one kind of file.
    private static func parse(_ setting: PatternSetting, for kind: MediaKind, twoWay: Bool)
        -> Result<PathPattern, SettingError>
    {
        let error = { problem in
            SettingError(problem: problem, source: setting.source, text: setting.text)
        }
        return PathPattern.parse(setting.text, for: kind)
            .mapError { error(.invalidPattern(kind, $0)) }
            .flatMap { twoWay ? .failure(error(.patternInTwoWaySync(kind))) : .success($0) }
    }
}
