import ArgumentParser
import FilesKit

/// The options for patterns, which several commands use.
struct PatternOptions: ParsableArguments {
    @Option(
        name: .long,
        help: ArgumentHelp(
            "Where images go in the destination, by their tags, such as '{year}/{month}/{file}'. See PATTERNS",
            valueName: "pattern"))
    var imagePath: String?

    @Option(
        name: .long,
        help: ArgumentHelp(
            "Where music goes in the destination, such as '{artist}/{album}/{track} {title}'. See PATTERNS",
            valueName: "pattern"))
    var musicPath: String?

    @Option(
        name: .long,
        help: ArgumentHelp(
            "Where videos go in the destination, such as '{year}/{month}/{file}'. See PATTERNS",
            valueName: "pattern"))
    var videoPath: String?

    @Flag(name: .customLong("no-patterns"), help: "Turn off the patterns in .files")
    var noPatterns: Bool = false

    /// Returns the patterns for a command.
    ///
    /// An option replaces the pattern in the `.files` file of the right directory. The replaced
    /// pattern is not parsed, so it does not have to be valid.
    ///
    /// - Parameters:
    ///   - config: The settings from the `.files` files.
    ///   - twoWay: Pass `true` for a two-way sync, which cannot use patterns.
    /// - Returns: The patterns, or all errors for which the command must stop. The user can then
    ///   correct all of them at once.
    func patterns(_ config: Config, twoWay: Bool = false) -> Result<
        PathPatterns, SettingErrors
    > {
        let flags = [
            MediaKind.image: imagePath, .music: musicPath, .video: videoPath,
        ].compactMapValues {
            $0.map { PatternSetting($0, from: .commandLine) }
        }
        let settings = noPatterns ? [:] : config.patterns
        let errors = config.errors.filter { !(noPatterns && $0.isAboutPattern) }
        let patterns = PathPatterns.parse(
            settings.merging(flags) { _, flag in flag }, twoWay: twoWay)
        return switch patterns {
            case .success where errors.isEmpty: patterns
            case .success: .failure(SettingErrors(errors))
            case .failure(let wrong): .failure(SettingErrors(errors + wrong.all))
        }
    }
}
