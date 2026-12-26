import ArgumentParser
import FilesKit

/// The options of every command that names media files by their tags
struct PatternOptions: ParsableArguments {
    @Option(
        name: .long,
        help: ArgumentHelp(
            "Where images go in the destination, by their tags, such as '{year}/{month}/{file}'",
            valueName: "pattern"))
    var imagePath: String?

    @Option(
        name: .long,
        help: ArgumentHelp(
            "Where music goes in the destination, such as '{artist}/{album}/{track} {title}'",
            valueName: "pattern"))
    var musicPath: String?

    @Option(
        name: .long,
        help: ArgumentHelp(
            "Where videos go in the destination, such as '{year}/{month}/{file}'",
            valueName: "pattern"))
    var videoPath: String?

    @Flag(name: .customLong("no-patterns"), help: "Turn off the patterns in .files")
    var noPatterns: Bool = false

    /// The patterns of a run: a flag's, or else the one in the right directory's `.files`.
    /// Only the pattern that applies is read, so a flag also replaces a wrong one.
    func patterns(_ config: Config, twoWay: Bool = false) -> Result<
        PathPatterns, PatternSettingError
    > {
        let flags = [
            MediaKind.image: imagePath, .music: musicPath, .video: videoPath,
        ].compactMapValues {
            $0.map { PatternSetting($0, from: .commandLine) }
        }
        let settings = noPatterns ? [:] : config.patterns
        return PathPatterns.parse(
            settings.merging(flags) { _, flag in flag }, twoWay: twoWay)
    }
}

extension Result where Failure == PatternSettingError {
    /// The value, or else the error printed and the exit code for it: 2 in every command, before
    /// any file is touched
    func orExit() throws -> Success {
        switch self {
            case .success(let value): return value
            case .failure(let error):
                OutputFormatter.printError(error)
                Status.failed(error.localizedDescription)
                throw ExitCode(2)
        }
    }
}
