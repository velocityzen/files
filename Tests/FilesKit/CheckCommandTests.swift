import Foundation
import Testing

@testable import FilesKit
@testable import files

@Suite("files check")
struct CheckCommandTests {
    /// Runs the command in a folder with these files, and gives its text without the folder's path
    private func check(_ arguments: [String], files: [String: String]) async throws -> (
        status: Int32, output: String
    ) {
        try await Sides.with(left: files.mapValues { Data($0.utf8) }) { sides in
            let result = try TestHelpers.runFiles(["check"] + arguments, in: sides.left)
            let output = String(decoding: result.stdout, as: UTF8.self)
            return (
                result.status,
                output.split(separator: "\n", omittingEmptySubsequences: false)
                    .map { line in
                        line.firstRange(of: "/.files: ").map { "…" + line[$0.lowerBound...] }
                            ?? String(line)
                    }
                    .joined(separator: "\n")
            )
        }
    }

    @Test("Right settings give no problem, and a path for each pattern")
    func right() async throws {
        let text = """
            dryRun = yes # to be sure
            videoPath = {show}/{season}x{episode:pad(3)} {title}
            musicPath = {album_artist|artist}/{album}/{disc:gt(1)-}{track} {title}
            imagePath = {year}/{month}/{file}
            """
        for arguments in [[], ["."], [".files"]] {
            let result = try await check(arguments, files: [".files": text])
            #expect(result.status == 0)
            #expect(
                result.output.hasSuffix(
                    """
                    .files: no problems
                      imagePath gives paths such as 2026/12/IMG_0001.JPG
                      musicPath gives paths such as Album Artist/Album/1-03 Title.flac
                      videoPath gives paths such as Show/01x007 Title.MOV

                    """))
        }
    }

    @Test("Every problem is there, in the order of the lines, and right patterns too")
    func wrong() async throws {
        let text = """
            musicPath = {artist}/{titel}
            dryRun = ture

            imagePath = {year}/{file}
            """
        let result = try await check(["."], files: [".files": text])
        #expect(result.status == 2)
        #expect(
            result.output == """
                …/.files: 2 problems
                  line 1: musicPath is not a valid pattern: unknown tag {titel}. \
                Did you mean {title}? (character 11)
                    {artist}/{titel}
                              ^
                  line 2: `ture` is not a value for `dryRun`. Write true or false
                  imagePath gives paths such as 2026/IMG_0001.JPG

                """)
    }

    @Test("Patterns with two-way sync are a problem, because sync stops at them")
    func twoWay() async throws {
        let text = "twoWay = true\nimagePath = {file}\nmusicPath = {file}\n"
        let result = try await check([], files: [".files": text])
        #expect(result.status == 2)
        #expect(result.output.contains("2 problems\n  line 2: imagePath names files in one"))
        #expect(!result.output.contains("gives paths"))
    }

    @Test("Each path is checked, also after one that is wrong or has no .files")
    func severalPaths() async throws {
        let files = ["a/.files": "x", "b/.files": "dryRun = no", "c/other.txt": ""]
        let result = try await check(["a", "b", "c", "d"], files: files)
        #expect(result.status == 2)
        #expect(result.output.contains("…/.files: no problems"))
        #expect(
            result.output.components(separatedBy: "cannot be read: there is no such file").count
                == 3)
        #expect(try await check(["b"], files: files).status == 0)
        #expect(try await check(["a", "b"], files: files).status == 2)
    }

    @Test("The help has every tag, filter and setting, fits a terminal, and its patterns are right")
    func help() throws {
        let words = Set(
            PatternHelp.patterns.split { !($0.isLetter || $0 == "_") }.map(String.init))
        #expect(PathTag.allCases.allSatisfy { words.contains($0.rawValue) })
        #expect(TagFilter.allCases.allSatisfy { words.contains($0.rawValue) })
        for key in ConfigKey.allCases {
            #expect(PatternHelp.settings.contains("  \(key.rawValue) "))
        }
        let both = PatternHelp.patterns + "\n" + PatternHelp.settings
        #expect(both.split(separator: "\n").allSatisfy { $0.count <= 80 })

        let examples = PatternHelp.patterns.split(separator: "\n")
            .compactMap { $0.split(separator: "  ").first.map(String.init) }
            .filter { $0.contains("{") && $0.contains("}") }
            .map { $0.trimmingCharacters(in: ["'", " "]) }
        #expect(examples.count == 7)
        for example in examples {
            #expect(
                MediaKind.allCases.contains {
                    if case .success = PathPattern.parse(example, for: $0) { true } else { false }
                }, "\(example)")
        }

        for command in ["cp", "sync", "compare", "tags", "check"] {
            let help = Files.helpMessage(
                for: Files.configuration.subcommands.first { $0._commandName == command }
                    ?? Files.self, columns: 80)
            #expect(help.contains(PatternHelp.patterns), "\(command)")
        }
    }
}
