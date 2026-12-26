import FilesKit

/// The parts of a pattern and the settings of a `.files`, for the help of the commands. The
/// names come from the lists that the readers use, so the help can't miss one.
enum PatternHelp {
    static let patterns =
        """
        PATTERNS
          A pattern gives each copied file its folders and its name, by its tags:
          '{album_artist|artist}/{album}/{disc:gt(1)-}{track} {title}'
          Use it with --image-path, --music-path or --video-path, or in a .files
          with imagePath, musicPath or videoPath.

        \(tags)

          {year}             The value of a tag
          {camera|make}      The first of these tags that has a value
          {genre|"Other"}    The tag, or the text in quotes if it has no value
          {track:pad(3)}     A number with three digits or more. pad(1) adds no
                             zeros. Without pad, the album decides
          {disc:gt(1)-}      The disc and a -, only if the album has more than one.
                             For track and disc. lt(9) is fewer than 9, and
                             eq(1) is exactly 1
          {title:titlecase}  Each Word With A Capital. The others are lowercase and
                             uppercase. For all tags that are no number
          {artist:first(1)}  The first character. Others are last(4), replace(_, -)
                             and truncate(40), which ends with a whole word
          /                  The end of a folder name
          \\{                 The character {, and so for \\}, \\", \\# and \\\\

          A file keeps its extension. In a shell, use single quotes.
          'files check' checks the patterns in a .files. 'files tags' shows the tags
          of a file, and with --pattern the path that it gets.
        """

    static let settings =
        """
        SETTINGS
        \(ConfigKey.allCases.map { line($0.rawValue, $0.allowed) }.joined(separator: "\n"))
        """

    private static let tags =
        (MediaKind.allCases.map { kind in
            let own = PathTag.tags(of: kind).filter { !PathTag.ofEveryFile.contains($0) }
            return line("\(kind.rawValue.capitalized) tags", list(own))
        } + [line("Tags of all files", list(PathTag.ofEveryFile))])
        .joined(separator: "\n")

    private static let indent = 21

    private static func line(_ name: String, _ text: String) -> String {
        "  " + name.padding(toLength: indent - 2, withPad: " ", startingAt: 0) + text
    }

    /// The names with commas, in lines that fit in a terminal of 80 columns
    private static func list(_ tags: [PathTag]) -> String {
        tags.map(\.rawValue).reduce(into: [""]) { lines, name in
            let line = lines.removeLast()
            let longer = line.isEmpty ? name : "\(line), \(name)"
            lines += indent + longer.count < 79 ? [longer] : ["\(line),", name]
        }
        .joined(separator: "\n" + String(repeating: " ", count: indent))
    }
}
