import ArgumentParser
import Foundation
import Testing

@testable import FilesKit
@testable import files

@Suite("CLI output")
struct CLIOutputTests {
    @Test("compare --format json writes only JSON to stdout, even with a .files present")
    func compareJSONIsClean() async throws {
        let workDir = try TestHelpers.createTestDirectory(files: [
            "left/.files": "recursive = true\n",
            "left/a.txt": "a",
            "right/b.txt": "b",
        ])

        defer {
            try? TestHelpers.cleanupTestDirectory(workDir)
        }

        let compare = try TestHelpers.runFiles(
            ["compare", "left", "right", "--format", "json"], in: workDir)

        #expect(compare.status == 1)
        #expect(compare.stderr.contains("Using config:"))
        let json = try #require(
            try JSONSerialization.jsonObject(with: compare.stdout) as? [String: Any])
        #expect(json["onlyInLeft"] as? [String] == ["a.txt"])

        // The documented snapshot workflow works on that output
        try compare.stdout.write(to: workDir.appendingPathComponent("snapshot.json"))
        let snapshot = try TestHelpers.runFiles(
            ["compare-snapshot", "snapshot.json", "snapshot.json"], in: workDir)
        #expect(snapshot.status == 0)
    }

    @Test("sync --format json writes only JSON to stdout in a dry run")
    func syncJSONIsClean() async throws {
        let workDir = try TestHelpers.createTestDirectory(files: [
            "left/.files": "verbose = true\n",
            "left/a.txt": "a",
        ])
        try FileManager.default.createDirectory(
            at: workDir.appendingPathComponent("right"), withIntermediateDirectories: true)

        defer {
            try? TestHelpers.cleanupTestDirectory(workDir)
        }

        let sync = try TestHelpers.runFiles(
            ["sync", "left", "right", "--format", "json", "--dry-run"], in: workDir)

        #expect(sync.status == 0)
        #expect(sync.stderr.contains("DRY RUN"))
        let json = try #require(
            try JSONSerialization.jsonObject(with: sync.stdout) as? [String: Any])
        #expect((json["operations"] as? [[String: String]])?.count == 1)
    }

    @Test("sync --dry-run reports a comparison error and exits non-zero")
    func dryRunReportsFailures() async throws {
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        var command = try Files.SyncCommand.parse([
            "/nonexistent-\(UUID().uuidString)", rightDir.path(percentEncoded: false),
            "--dry-run",
        ])

        await #expect(throws: ExitCode(1)) {
            try await command.run()
        }
    }

    @Test(
        "Two runs on the same folders print the same JSON",
        arguments: [
            ["compare", "left", "right"], ["compare", "left", "right", "--match-precision", "0.7"],
            ["sync", "left", "right", "--dry-run", "--deletions"],
            ["sync", "left", "right", "--dry-run", "--two-way"],
            ["cp", "left", "right", "--dry-run", "--show-more-right"],
            ["cp", "left", "closed/right"], ["tags", "left/a1.txt", "left/a2.txt"],
        ])
    func sameJSON(arguments: [String]) throws {
        var files: [String: String] = [:]
        for index in 0..<12 {
            files["left/a\(index).txt"] = "left"
            files["left/both\(index)/b.txt"] = "left"
            files["right/both\(index)/b.txt"] = "right"
            files["right/c\(index).txt"] = "right"
        }
        // Each copy into this folder fails, because a file has the name of the folder
        files["closed/right/both0"] = "a file"
        let directory = try TestHelpers.createTestDirectory(files: files)
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        for index in 0..<12 {
            try FileManager.default.createSymbolicLink(
                atPath: directory.appending(path: "left/link\(index)").path(percentEncoded: false),
                withDestinationPath: "a0.txt")
        }

        // Each process has another order for its dictionaries
        let outputs = try (0..<3).map { _ in
            if arguments[0] == "cp", !arguments.contains("--dry-run") {
                try FileManager.default.removeItem(at: directory.appending(path: "closed/right"))
                try FileManager.default.createDirectory(
                    at: directory.appending(path: "closed/right"),
                    withIntermediateDirectories: true)
                try Data("a file".utf8).write(to: directory.appending(path: "closed/right/both0"))
            }
            let result = try TestHelpers.runFiles(
                arguments + ["--format", "json"], in: directory)
            return String(decoding: result.stdout, as: UTF8.self)
        }
        #expect(outputs[0].count > 100)
        #expect(Set(outputs).count == 1)
    }

    @Test("The JSON has the message of an error, and not its name in the code")
    func jsonError() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["a/b/c.txt": "c"])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let result = try TestHelpers.runFiles(
            ["sync", "a", "a/b", "--format", "json"], in: directory)
        #expect(result.status == 1)
        let json = try #require(
            try JSONSerialization.jsonObject(with: result.stdout) as? [String: Any])
        let failures = try #require(json["failedOperations"] as? [[String: String]])
        #expect(
            failures.map { $0["error"] } == [
                DirectorySyncError.nestedDirectories("a/b", "a").localizedDescription
            ])
    }

    @Test("A value that cannot be written as JSON is an error")
    func noJSON() {
        #expect(throws: ExitCode(2)) { try OutputFormatter.printJSON([Double.nan]) }
    }

    /// Changes the title of a terminal and its color
    private static let escape = "\u{1B}]0;x\u{07}\u{1B}[31m\u{9B}7m"

    @Test(
        "No command sends the control codes of a name to the terminal",
        arguments: [
            ["compare", "L", "R", "--verbose"], ["compare", "L", "R", "--format", "summary"],
            ["compare", "L", "R/missing"],
            ["compare-snapshot", "R/old.json", "R/new.json", "--verbose"],
            ["compare-snapshot", "R/old.json", "L/N.txt"],
            ["cp", "L", "R", "--verbose"], ["cp", "L", "R", "--dry-run"],
            ["sync", "L", "R", "--deletions", "--verbose"],
            ["sync", "L", "R", "--two-way", "--conflict-resolution", "skip", "--dry-run"],
            ["sync", "L/missing", "R"],
            ["tags", "L/N.txt", "L/N.mp3"], ["tags", "L/N.mp3", "--pattern", "N{"],
            ["check", "L"], ["check", "R/missing"],
            ["cut", "L/N.cue", "--dry-run", "--verbose"], ["cut", "L/N.cue", "--encoding", "N"],
            ["cut", "L/N.txt"], ["cut", "L/missing"], ["cut", "L/N.cue"],
        ])
    func controlCodes(arguments: [String]) throws {
        let name = Self.escape
        let title = [UInt8]("TIT2".utf8) + [0, 0, 0, 5, 0, 0, 0, 0x1B, 0x5B, 0x37, 0x6D]
        let cue = """
            FILE "\(name).wav" WAVE
              TRACK 01 AUDIO
                TITLE "\(name)"
                INDEX 01 00:00:00
            """
        let difference = { (left: Set<String>) in
            try JSONEncoder().encode(
                DirectoryDifference(
                    onlyInLeft: left, onlyInRight: [], common: ["\(name).c"], modified: []))
        }
        let tree: [String: Data] = [
            "\(name)L/\(name).txt": Data("left".utf8),
            "\(name)L/\(name).new": Data(),
            "\(name)L/\(name).mp3": Data([0x49, 0x44, 0x33, 3, 0, 0, 0, 0, 0, 15] + title),
            "\(name)L/\(name).cue": Data(cue.utf8),
            "\(name)L/\(name).wav": Data("not a WAV file".utf8),
            "\(name)L/.files": Data("\(name) = 1\nimagePath = \(name){\n".utf8),
            "\(name)R/\(name).txt": Data("right".utf8),
            "\(name)R/\(name).old": Data(),
            "\(name)R/old.json": try difference(["\(name).a", "\(name).b"]),
            "\(name)R/new.json": try difference(["\(name).a"]),
        ]
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        for (path, content) in tree {
            let file = directory.appending(path: path)
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try content.write(to: file)
        }

        // L and R are the folders, and N is the name
        let arguments =
            [arguments[0]]
            + arguments.dropFirst().map { argument in
                argument.hasPrefix("-")
                    ? argument
                    : argument.replacing(/^[LR]/) { "\(name)\($0.output)" }
                        .replacing(/N/) { _ in name }
            }
        let result = try TestHelpers.runFiles(arguments, in: directory)
        let output = String(decoding: result.stdout, as: UTF8.self) + result.stderr
        #expect(!output.isEmpty)
        let codes = output.unicodeScalars.filter {
            $0.properties.generalCategory == .control && $0 != "\n"
        }
        #expect(codes.isEmpty, "\(output.debugDescription)")
    }
}
