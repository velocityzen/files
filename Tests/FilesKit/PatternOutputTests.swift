import Foundation
import Synchronization
import Testing

@testable import FilesKit
@testable import files

@Suite("Output for files that a pattern names")
struct PatternOutputTests {
    /// One photo to copy, one without a date, one whose new path is taken, and a text file
    static let left = [
        "DCIM/a.jpg": Photo(date: "2026:03:04 05:06:07").data,
        "DCIM/b.jpg": Photo(date: "2026:03:04 05:06:07", pixels: "b").data,
        "DCIM/undated.jpg": Photo(make: "Canon").data,
        "notes.txt": Data("notes".utf8),
    ]
    static let right = ["2026/b.jpg": Photo(date: "2026:03:04 05:06:07", pixels: "other").data]
    static let taken = "its new path 2026/b.jpg is taken by a different file"

    static func run(_ command: String, _ arguments: String...) async throws -> (
        status: Int32, stdout: String, stderr: String, reports: [SentStatus]
    ) {
        try await Sides.with(left: left, right: right) { sides in
            let result = try TestHelpers.runFiles(
                [command, sides.leftPath, sides.rightPath, "--image-path", "{year}/{file}"]
                    + arguments,
                in: sides.left)
            return (
                result.status, String(decoding: result.stdout, as: UTF8.self), result.stderr,
                result.reports
            )
        }
    }

    static func json(_ text: String) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    @Test("A dry run and a copy show both names, and each skipped file with its reason")
    func copyText() async throws {
        let dryRun = try await Self.run("cp", "--dry-run", "--verbose")
        let copy = try await Self.run("cp", "--verbose")
        for result in [dryRun, copy] {
            // A skipped file alone is no failure
            #expect(result.status == 0)
            #expect(result.stdout.contains("\n + DCIM/a.jpg -> 2026/a.jpg\n"))
            #expect(result.stdout.contains("\n + notes.txt\n"))
            #expect(result.stdout.contains("  ! DCIM/undated.jpg: no value for {year}\n"))
            #expect(result.stdout.contains("  ! DCIM/b.jpg: \(Self.taken)\n"))
        }
        // The progress line, with the size of the copy
        #expect(copy.stdout.contains(" + DCIM/a.jpg -> 2026/a.jpg ("))
        #expect(copy.stdout.contains("Summary: 2 succeeded, 0 failed"))
    }

    @Test(
        "A dry run lists each file and its new path, unless a user turned the list off",
        arguments: ["cp", "sync"])
    func dryRunLists(command: String) async throws {
        let pattern = "imagePath = {year}/{file}\n"
        let cases: [(settings: String, arguments: [String], isListed: Bool)] = [
            ("", ["--dry-run"], true), ("dryRun = true\n", [], true),
            ("verbose = true\n", ["--dry-run"], true), ("verbose\n", ["--dry-run"], true),
            ("verbose = false\n", ["--dry-run"], false),
            ("verbose = false\n", ["--dry-run", "--verbose"], true),
            ("verbose = true\n", ["--dry-run", "--no-verbose"], false),
            ("", ["--dry-run", "--no-verbose"], false),
        ]
        for (settings, arguments, isListed) in cases {
            let right = Self.right.merging([".files": Data((settings + pattern).utf8)]) { $1 }
            try await Sides.with(left: Self.left, right: right) { sides in
                let result = try TestHelpers.runFiles(
                    [command, sides.leftPath, sides.rightPath] + arguments, in: sides.left)
                let output = String(decoding: result.stdout, as: UTF8.self)
                let list = "Copy (2)\n + DCIM/a.jpg -> 2026/a.jpg\n + notes.txt\n"
                #expect(output.contains(list) == isListed, "\(settings)\(arguments)")
                #expect(output.contains("Copy (2)\n"))
                // The list is all that a dry run adds: the settings are for --verbose
                let isVerbose = settings.contains("true\n") && settings.contains("verbose")
                #expect(
                    result.stderr.contains("Config settings:")
                        == (arguments.contains("--verbose")
                            || isVerbose && !arguments.contains("--no-verbose")))
                #expect(try TestHelpers.contents(of: sides.right).count == 2)
            }
        }
    }

    @Test("A copy lists its files at the end only with --verbose or verbose = true")
    func copyLists() async throws {
        for (settings, isListed) in [("", false), ("verbose = true\n", true)] {
            let right = [".files": Data(settings.utf8)]
            try await Sides.with(left: ["notes.txt": Data("notes".utf8)], right: right) { sides in
                let result = try TestHelpers.runFiles(
                    ["cp", sides.leftPath, sides.rightPath], in: sides.left)
                let output = String(decoding: result.stdout, as: UTF8.self)
                #expect(output.contains("Copy (1)\n + notes.txt\n") == isListed)
            }
        }
    }

    @Test("The JSON of a sync holds the new path and the reason")
    func syncJSON() async throws {
        let result = try await Self.run("sync", "--format", "json", "--dry-run")
        let operations = try #require(
            try Self.json(result.stdout)["operations"] as? [[String: String]])
        let byPath = Dictionary(uniqueKeysWithValues: operations.map { ($0["path"] ?? "", $0) })
        #expect(byPath["DCIM/a.jpg"]?["type"] == "+")
        #expect(byPath["DCIM/a.jpg"]?["newPath"] == "2026/a.jpg")
        #expect(byPath["DCIM/a.jpg"]?["right"]?.hasSuffix("/2026/a.jpg") == true)
        #expect(byPath["DCIM/b.jpg"]?["reason"] == Self.taken)
        #expect(byPath["DCIM/undated.jpg"]?["reason"] == "no value for {year}")
        #expect(byPath["notes.txt"]?.keys.contains("newPath") == false)
    }

    @Test("A compare shows the new path of a file that only the left has, and each reason")
    func compareText() async throws {
        let result = try await Self.run("compare", "--verbose")
        #expect(result.status == 1)
        #expect(result.stdout.contains(" + DCIM/a.jpg -> 2026/a.jpg\n"))
        #expect(result.stdout.contains(" ^ DCIM/b.jpg (matched with: 2026/b.jpg)\n"))
        #expect(result.stdout.contains("⚠ Skipped (1):\n  ! DCIM/undated.jpg: no value for {year}"))
    }

    @Test("The JSON of a compare holds new paths and reasons, and reads back as a snapshot")
    func compareJSON() async throws {
        let result = try await Self.run("compare", "--format", "json")
        let json = try Self.json(result.stdout)
        #expect(json["onlyInLeft"] as? [String] == ["DCIM/a.jpg", "notes.txt"])
        #expect(json["skipped"] as? [String] == ["DCIM/undated.jpg"])
        #expect(
            json["skipReasons"] as? [String: String] == ["DCIM/undated.jpg": "no value for {year}"])
        #expect(
            json["newPaths"] as? [String: String]
                == ["DCIM/a.jpg": "2026/a.jpg", "DCIM/b.jpg": "2026/b.jpg"])
        let snapshot = try JSONDecoder().decode(
            DirectoryDifference.self, from: Data(result.stdout.utf8))
        #expect(snapshot.rightPath(for: "DCIM/a.jpg") == "2026/a.jpg")
        #expect(snapshot.skipReason(for: "DCIM/undated.jpg").description == "no value for {year}")
    }

    @Test("The summaries count skipped files")
    func summaries() async throws {
        let sync = try await Self.run("sync", "--format", "summary", "--dry-run")
        #expect(sync.stdout.contains("Copy: 2\n"))
        #expect(sync.stdout.contains("Skipped: 2\n"))
        let compare = try await Self.run("compare", "--format", "summary")
        #expect(compare.stdout.contains("Only in left: 2\n"))
        #expect(compare.stdout.contains("Skipped: 1\n"))
    }

    @Test("The status says that tags are read, and then what the command does again")
    func status() async throws {
        let result = try await Self.run("cp")
        let messages = result.reports.compactMap(\.message)
        #expect(messages.contains("Reading tags of 3 files"))
        let start = try #require(messages.first)
        #expect(start.hasPrefix("Copying "))
        #expect(messages.prefix(3) == [start, "Reading tags of 3 files", start])
        // stderr is no terminal here
        #expect(!result.stderr.contains("Reading tags"))
    }

    @Test("A terminal gets one row for the tags, cleared once all are read")
    func terminalRow() {
        let output = Mutex("")
        let progress = TagProgress(then: "Copying") { text in output.withLock { $0 += text } }
        progress.show(read: 0, of: 100)
        progress.show(read: 64, of: 100)
        progress.show(read: 100, of: 100)
        let clear = "\r\u{001B}[K"
        #expect(
            output.withLock { $0 }
                == "\(clear)Reading tags: 0 of 100\(clear)Reading tags: 64 of 100\(clear)")
    }

    @Test("The reading of tags is told in groups, up to the last file")
    func groups() async throws {
        let files = Dictionary(
            uniqueKeysWithValues: (1...40).map { ("\($0).jpg", Photo(make: "\($0)").data) })
        try await Sides.with(left: files) { sides in
            let calls = Mutex<[[Int]]>([])
            let diff = try await directoryDifference(
                left: sides.leftPath, right: sides.rightPath, concurrentReads: 1,
                patterns: try .image("{make}/{file}"),
                onTagsRead: { read, total in calls.withLock { $0.append([read, total]) } }
            ).get()
            #expect(calls.withLock { $0 } == [[0, 40], [16, 40], [32, 40], [40, 40]])
            #expect(diff.newPaths.count == 40)

            let most = try await directoryDifference(
                left: sides.leftPath, right: sides.rightPath, concurrentReads: .max,
                patterns: try .image("{make}/{file}")
            ).get()
            #expect(most.newPaths == diff.newPaths)
        }
    }
}
