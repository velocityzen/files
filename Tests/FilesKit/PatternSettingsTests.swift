import Foundation
import Testing

@testable import FilesKit
@testable import files

@Suite("Patterns in .files and on the command line")
struct PatternSettingsTests {
    static let photo = Photo(date: "2026:03:04 05:06:07", make: "Canon").data
    static let commands = ["compare", "sync", "cp"]

    /// Runs a command on two folders, and gives what is on the right after it
    static func run(
        _ arguments: [String], left: String? = nil, right: String? = nil
    ) async throws -> (status: Int32, stderr: String, right: Set<String>) {
        try await Sides.with(
            left: ["a.jpg": photo].merging(left.map { [".files": Data($0.utf8)] } ?? [:]) { $1 },
            right: right.map { [".files": Data($0.utf8)] } ?? [:]
        ) { sides in
            let result = try TestHelpers.runFiles(
                [arguments[0], sides.leftPath, sides.rightPath] + arguments.dropFirst(),
                in: sides.left)
            let files = try TestHelpers.contents(of: sides.right).keys.filter { $0 != ".files" }
            return (result.status, result.stderr, Set(files))
        }
    }

    @Test("A flag goes before the destination's .files, and the source's sets nothing")
    func order() async throws {
        let right = "imagePath = {year}/{file}\n"
        let left = "imagePath = left/{file}\n"
        #expect(try await Self.run(["cp"], right: right).right == ["2026/a.jpg"])
        #expect(
            try await Self.run(["cp", "--image-path", "{make}/{file}"], right: right).right
                == ["Canon/a.jpg"])
        #expect(try await Self.run(["cp"], left: left, right: right).right == ["2026/a.jpg"])
        #expect(try await Self.run(["cp"], left: left).right == ["a.jpg"])
        #expect(try await Self.run(["sync"], left: left).right == ["a.jpg"])
    }

    @Test("A pattern in the source's .files is reported", arguments: commands)
    func warning(command: String) async throws {
        let result = try await Self.run([command], left: "imagePath = left/{file}\n")
        #expect(result.stderr.contains("Warning: ignoring 'imagePath = left/{file}'"))
    }

    @Test("--no-patterns turns off the ones in .files, and a flag stays")
    func noPatterns() async throws {
        let right = "imagePath = {year}/{file}\n"
        #expect(try await Self.run(["cp", "--no-patterns"], right: right).right == ["a.jpg"])
        let both = ["cp", "--no-patterns", "--image-path", "{make}/{file}"]
        #expect(try await Self.run(both, right: right).right == ["Canon/a.jpg"])
        // Also a way past a wrong one
        let wrong = try await Self.run(["cp", "--no-patterns"], right: "imagePath = {yaer}\n")
        #expect(wrong.status == 0)
    }

    @Test("A wrong pattern stops the command before it changes a file", arguments: commands)
    func invalid(command: String) async throws {
        let inFile = try await Self.run([command], right: "imagePath = {yaer}/{file}\n")
        #expect(inFile.status == 2)
        #expect(inFile.right.isEmpty)
        #expect(
            inFile.stderr.contains(
                """
                /.files, line 1: imagePath is not a valid pattern: unknown tag {yaer}. \
                Did you mean {year}? (character 2)
                  {yaer}/{file}
                   ^

                """))

        let flag = try await Self.run([command, "--image-path", "{year}/"])
        #expect(flag.status == 2)
        #expect(flag.right.isEmpty)
        #expect(
            flag.stderr.contains(
                "Error: --image-path is not a valid pattern: "
                    + "the pattern ends in `/` and has no file name (character 7)"))

        // Without a value, and with the rest in a comment
        for line in ["imagePath =", "imagePath = {make|\"#1\"}/{file}"] {
            let result = try await Self.run([command], right: line + "\n")
            #expect(result.status == 2, "\(line)")
            #expect(result.right.isEmpty, "\(line)")
        }
    }

    @Test("Two-way sync stops at a pattern before it changes a file")
    func twoWay() async throws {
        let pattern = "imagePath = {year}/{file}\n"
        let inFile = try await Self.run(["sync", "--two-way"], right: pattern)
        #expect(inFile.status == 2)
        #expect(inFile.right.isEmpty)
        #expect(inFile.stderr.contains("Turn off one of them with --no-patterns or --no-two-way"))

        let flag = try await Self.run(
            ["sync", "--image-path", "{year}/{file}"], right: "twoWay = true\n")
        #expect(flag.status == 2)
        #expect(flag.right.isEmpty)

        let without = try await Self.run(["sync", "--two-way", "--no-patterns"], right: pattern)
        #expect(without.status == 0)
        #expect(without.right == ["a.jpg"])
    }

    @Test("\\# is a # in a pattern, and # starts a comment")
    func numberSign() async throws {
        let escaped = try await Self.run(["cp"], right: "imagePath = \\#{day}/{file} # by day\n")
        #expect(escaped.right == ["#04/a.jpg"])
        let flag = try await Self.run(["cp", "--image-path", "#{day}/{file}"])
        #expect(flag.right == ["#04/a.jpg"])
    }

    @Test("--verbose shows the pattern as it was written")
    func verbose() async throws {
        let line = "imagePath = \\#{day}/{file}"
        let result = try await Self.run(["cp", "--verbose"], right: line + "\n")
        #expect(result.stderr.contains("  \(line)\n"))
    }
}
