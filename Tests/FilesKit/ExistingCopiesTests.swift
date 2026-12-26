import Foundation
import Hegel
import HegelTesting
import Testing

@testable import FilesKit
@testable import files

@Suite("A dry run finds what the destination has under another name")
struct ExistingCopiesTests {
    static let march = Photo(date: "2026:03:04 05:06:07", pixels: "march").data
    static let other = Photo(date: "2026:03:04 05:06:07", pixels: "other").data

    /// The other name of each file that would be copied, or "" if it has none
    private static func copies(_ results: [OperationResult]) -> [String: String] {
        Dictionary(
            uniqueKeysWithValues: results.operations.filter { $0.type == .copy }
                .map { ($0.relativePath, $0.existingPath ?? "") })
    }

    /// Each way to run lists the destination in its own way
    @Test(
        "After a change of the pattern, each file has its old name",
        arguments: [(false, false), (false, true), (true, false)], [1, 0.6])
    func changedPattern(mode: (deletions: Bool, showMoreRight: Bool), precision: Double)
        async throws
    {
        let left = ["DCIM/a.jpg": Self.march, "DCIM/b.jpg": Self.other]
        let right = ["2026/a.jpg": Self.march, "DCIM/b.jpg": Self.other]
        try await Sides.with(left: left, right: right) { sides in
            let patterns = try PathPatterns.image("{year}/{month}/{file}")
            let results = await sides.sync(
                patterns, deletions: mode.deletions, showMoreRight: mode.showMoreRight,
                dryRun: true, matchPrecision: precision)
            #expect(
                Self.copies(results) == ["DCIM/a.jpg": "2026/a.jpg", "DCIM/b.jpg": "DCIM/b.jpg"])
            #expect(try TestHelpers.contents(of: sides.right) == right)

            // A real run copies as before, and does not look
            let copied = await sides.sync(patterns)
            #expect(Self.copies(copied) == ["DCIM/a.jpg": "", "DCIM/b.jpg": ""])
        }
    }

    @Test("The file of another source file is no copy under another name")
    func paired() async throws {
        let left = ["x/a.jpg": Self.march, "y/b.jpg": Self.march]
        try await Sides.with(left: left, right: ["2026/a.jpg": Self.march]) { sides in
            for deletions in [false, true] {
                let results = await sides.sync(
                    try PathPatterns.image("{year}/{file}"), deletions: deletions, dryRun: true)
                #expect(Self.copies(results) == ["y/b.jpg": ""])
            }
        }
    }

    @Test("Only the same content counts, however far two files are the same")
    func content() async throws {
        // The first difference is past the part that is read first
        let long = String(repeating: "p", count: 100_000)
        let left = Photo(date: "2026:03:04 05:06:07", pixels: long + "1").data
        let right = [
            "a/1.jpg": Photo(date: "2026:03:04 05:06:07", pixels: long + "2").data,
            "a/2.jpg": Photo(date: "2026:03:04 05:06:07", pixels: long).data,
        ]
        let patterns = try PathPatterns.image("{year}/{file}")
        try await Sides.with(left: ["a.jpg": left], right: right) { sides in
            #expect(Self.copies(await sides.sync(patterns, dryRun: true)) == ["a.jpg": ""])
            try left.write(to: sides.right.appendingPathComponent("a/3.jpg"))
            #expect(Self.copies(await sides.sync(patterns, dryRun: true)) == ["a.jpg": "a/3.jpg"])
            // An ignored file is not part of the destination
            let ignoring = await sides.sync(patterns, dryRun: true, ignore: ["3.jpg"])
            #expect(Self.copies(ignoring) == ["a.jpg": ""])
        }
    }

    @Test("Without a pattern, nothing is looked for")
    func noPattern() async throws {
        try await Sides.with(left: ["a.jpg": Self.march], right: ["b.jpg": Self.march]) { sides in
            #expect(Self.copies(await sides.sync(PathPatterns(), dryRun: true)) == ["a.jpg": ""])
        }
    }

    @Test(
        "A file that nobody can read has no copy, and stops nothing", .enabled(if: Closed.canClose))
    func unreadable() async throws {
        let right = ["old/a.jpg": Self.march, "sub/b.jpg": Self.march]
        try await Sides.with(left: ["a.jpg": Self.march], right: right) { sides in
            let closed = ["old/a.jpg", "sub"].map { sides.right.appending(path: $0) }
            let results = try await Closed.with(closed) {
                await sides.sync(try PathPatterns.image("{year}/{file}"), dryRun: true)
            }
            #expect(results.failed == 0)
            #expect(Self.copies(results) == ["a.jpg": ""])
        }
    }

    @Test("Text, summary and JSON tell it", arguments: ["cp", "sync"])
    func output(command: String) async throws {
        let left = ["DCIM/a.jpg": Self.march, "DCIM/b.jpg": Self.other]
        try await Sides.with(left: left, right: ["old/a.jpg": Self.march]) { sides in
            func run(_ more: String...) throws -> String {
                let result = try TestHelpers.runFiles(
                    [command, sides.leftPath, sides.rightPath, "--image-path", "{year}/{file}"]
                        + more, in: sides.left)
                #expect(result.status == 0)
                return String(decoding: result.stdout, as: UTF8.self)
            }
            let note = "⚠ Already in the destination under another name: 1 of the files to copy\n"
            let line = " + DCIM/a.jpg -> 2026/a.jpg (the destination has it as old/a.jpg)\n"
            let text = try run("--dry-run")
            #expect(text.contains(line) && text.contains(note))
            #expect(text.contains("\n + DCIM/b.jpg -> 2026/b.jpg\n"))
            let short = try run("--dry-run", "--no-verbose")
            #expect(!short.contains(line) && short.contains(note))
            #expect(
                try run("--dry-run", "--format", "summary")
                    .contains("\nAlready there under another name: 1\n"))
            let json = try PatternOutputTests.json(run("--dry-run", "--format", "json"))
            let operations = try #require(json["operations"] as? [[String: Any]])
            #expect(
                Set(operations.map { $0["existingPath"] as? String }) == ["old/a.jpg", nil])
            // Last, as it copies the files
            #expect(try !run("--verbose").contains("the destination has it"))
        }
    }
}

@Suite("Properties of copies under another name", .hegel)
struct ExistingCopiesProperties {
    /// Few contents, all of one size, so that many files are the same
    static let content = Gen<Data> { tc in
        let year = try tc.draw(.element(of: ["2025", "2026"]))
        let pixels = try tc.draw(.element(of: ["1", "2"]))
        return Photo(date: "\(year):03:04 05:06:07", pixels: pixels).data
    }

    static func tree(_ folders: [String]) -> Gen<[String: Data]> {
        Gen { tc in
            let path = Hegel.zip(.element(of: folders), .element(of: ["x.jpg", "y.jpg"]))
                .map { "\($0)/\($1)" }
            let files = try tc.draw(.array(of: Hegel.zip(path, content), count: 0...5))
            return Dictionary(files) { first, _ in first }
        }
    }

    static func newPath(_ path: String, _ content: Data) -> String {
        let year = content.firstRange(of: Data("2025:".utf8)) == nil ? "2026" : "2025"
        return "\(year)/\(path.suffix(5))"
    }

    /// A copy has another name in the destination exactly if a file there, which is at no
    /// source file's new path, has the same content: its own old path first, and otherwise the
    /// first by name. All ways to run say the same.
    @Test(.hegel(testCases: 200))
    func matchesTheModel() async throws {
        try await property(
            reaching: ["old path", "another name", "no copy", "same content at a new path"]
        ) { tc in
            let left = try tc.draw(Self.tree(["a", "b", "2025"]), named: "left")
            let right = try tc.draw(Self.tree(["a", "b", "2025", "2026"]), named: "right")
            let deletions = try tc.draw(.bool(), named: "deletions")
            let patterns = try PathPatterns.image("{year}/{file}")
            let newPaths = Set(left.map { Self.newPath($0.key, $0.value) })
            let free = right.filter { !newPaths.contains($0.key) }

            try await Sides.with(left: left, right: right) { sides in
                let results = await sides.sync(patterns, deletions: deletions, dryRun: true)
                #expect(results.failed == 0)
                for operation in results.operations where operation.type == .copy {
                    let path = operation.relativePath
                    let content = try #require(left[path])
                    let expected =
                        free[path] == content
                        ? path : free.filter { $0.value == content }.keys.min()
                    #expect(operation.existingPath == expected, "\(path)")

                    try tc.event(
                        expected == nil ? "no copy" : expected == path ? "old path" : "another name"
                    )
                    if expected == nil, right.values.contains(content) {
                        try tc.event("same content at a new path")
                    }
                }
            }
        }
    }
}
