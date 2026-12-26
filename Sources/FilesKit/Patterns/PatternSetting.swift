import FP

/// A pattern as a user wrote it, before anyone read it
public struct PatternSetting: Sendable, Equatable {
    public let text: String
    public let source: SettingSource

    public init(_ text: String, from source: SettingSource) {
        self.text = text
        self.source = source
    }
}

extension PathPatterns {
    /// Reads the patterns of a run, or finds everything that is wrong with them
    /// - Parameter twoWay: Whether they are for a two-way sync, which can use none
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
