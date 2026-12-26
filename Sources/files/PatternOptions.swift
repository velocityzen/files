import ArgumentParser
import FilesKit

/// The options of every command that names media files by their tags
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

    /// The patterns of a run: a flag's, or else the one in the right directory's `.files`.
    /// Only the pattern that applies is read, so a flag also replaces a wrong one. Fails with
    /// everything that stops a run, so a user can correct all of it at once.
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
