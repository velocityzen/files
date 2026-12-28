import Foundation
import Hegel
import HegelTesting
import Testing

@testable import FilesKit

@Suite("Files that cannot be read", .enabled(if: Closed.canClose))
struct UnreadableFileTests {
    static let left = ["locked.txt": "aaaa", "new.txt": "new", "old.txt": "1", "same.txt": "s"]
        .mapValues { Data($0.utf8) }
    static let right = ["locked.txt": "bbbb", "extra.txt": "x", "old.txt": "2", "same.txt": "s"]
        .mapValues { Data($0.utf8) }

    // MARK: - Commands

    @Test(
        "A sync handles all other files, names the unreadable file and gives exit code 1",
        arguments: [["cp"], ["sync"], ["sync", "--deletions"]], [true, false])
    func sync(command: [String], isLeft: Bool) async throws {
        try await Sides.with(left: Self.left, right: Self.right) { sides in
            let locked = (isLeft ? sides.left : sides.right).appending(path: "locked.txt")
            let result = try await Closed.with([locked]) {
                try TestHelpers.runFiles(
                    command + [sides.leftPath, sides.rightPath, "--no-config"], in: sides.right)
            }
            let text = String(decoding: result.stdout, as: UTF8.self)

            #expect(result.status == 1)
            #expect(text.contains("❌ Failed Operations (1):\n  ✗ locked.txt\n"))
            #expect(text.contains("locked.txt: permission denied"))
            #expect(text.contains(" succeeded, 1 failed"))
            var expected = Self.left
            expected["locked.txt"] = Self.right["locked.txt"]
            if command.last != "--deletions" {
                expected["extra.txt"] = Self.right["extra.txt"]
            }
            #expect(try TestHelpers.contents(of: sides.right) == expected)
        }
    }

    @Test("A dry run names the unreadable file and gives exit code 1", arguments: ["text", "json"])
    func dryRun(format: String) async throws {
        try await Sides.with(left: Self.left, right: Self.right) { sides in
            let result = try await Closed.with([sides.left.appending(path: "locked.txt")]) {
                try TestHelpers.runFiles(
                    [
                        "sync", sides.leftPath, sides.rightPath, "--no-config", "--dry-run",
                        "--format", format,
                    ], in: sides.right)
            }
            let text = String(decoding: result.stdout, as: UTF8.self)

            #expect(result.status == 1)
            #expect(text.contains("locked.txt: permission denied"))
            #expect(text.contains("new.txt"))
            #expect(!text.contains("^ locked.txt"))
            #expect(try TestHelpers.contents(of: sides.right) == Self.right)
        }
    }

    @Test("A comparison shows the other differences and gives exit code 2")
    func compare() async throws {
        try await Sides.with(left: Self.left, right: Self.right) { sides in
            let result = try await Closed.with([sides.right.appending(path: "locked.txt")]) {
                try TestHelpers.runFiles(
                    ["compare", sides.leftPath, sides.rightPath, "--no-config", "--verbose"],
                    in: sides.right)
            }
            let text = String(decoding: result.stdout, as: UTF8.self)

            #expect(result.status == 2)
            #expect(text.contains("  ! locked.txt: Could not read "))
            #expect(text.contains(" + new.txt"))
            #expect(text.contains(" ^ old.txt"))
        }
    }

    @Test(
        "A comparison does not call the folders identical",
        arguments: zip(
            ["text", "json", "summary"],
            ["1 file(s) cannot be read", "\"identical\" : false", "Identical: unknown"]))
    func compareOnlyUnreadable(format: String, expected: String) async throws {
        try await Sides.with(left: ["a": Data("1".utf8)], right: ["a": Data("1".utf8)]) { sides in
            let result = try await Closed.with([sides.left.appending(path: "a")]) {
                try TestHelpers.runFiles(
                    [
                        "compare", sides.leftPath, sides.rightPath, "--no-config",
                        "--format", format,
                    ], in: sides.right)
            }
            #expect(result.status == 2)
            #expect(String(decoding: result.stdout, as: UTF8.self).contains(expected))
        }
    }

    // MARK: - Patterns

    @Test("A mirror keeps an unreadable file at the new path of a photo")
    func pattern() async throws {
        let photo = PatternSyncTests.march.data
        let other = Data(photo.reversed())
        let right = ["2026/IMG.JPG": other, "gone.txt": Data("x".utf8)]
        try await Sides.with(left: ["DCIM/IMG.JPG": photo], right: right) { sides in
            let results = try await Closed.with([sides.right.appending(path: "2026/IMG.JPG")]) {
                await sides.sync(try .image("{year}/{file}"), deletions: true)
            }
            #expect(results.failedOperations.map(\.operation.relativePath) == ["DCIM/IMG.JPG"])
            #expect(try TestHelpers.contents(of: sides.right) == ["2026/IMG.JPG": other])
        }
    }

    // MARK: - Properties

    /// The two trees, and the files that cannot be read.
    private struct Setup {
        let sides: Sides
        let trees: (left: Trees.Tree, right: Trees.Tree)
        /// The relative paths of the files that cannot be read.
        let closed: (left: [String], right: [String])
        let precision: Double

        var closedFiles: [URL] {
            closed.left.map { sides.left.appending(path: $0) }
                + closed.right.map { sides.right.appending(path: $0) }
        }

        init(_ tc: TestCase) async throws {
            let trees = try tc.draw(
                .oneOf(
                    Trees.pair(clashes: false), DirectoryDifferenceProperties.similarTrees,
                    DirectoryDifferenceProperties.renamedTrees,
                    DirectoryDifferenceProperties.renamedTrees),
                named: "trees")
            // Mostly a precision that pairs files with two names
            precision = try tc.draw(
                .oneOf(
                    .just(1), DirectoryDifferenceProperties.matchPrecision,
                    .element(of: [0, 0.5, 0.8])),
                named: "precision")
            let setup = try DirectorySyncProperties.setUp(trees, tc)
            sides = Sides(left: setup.left, right: setup.right)
            self.trees = (setup.leftTree, setup.rightTree)
            closed = (
                try setup.leftTree.keys.sorted().filter {
                    try tc.draw(.bool(probability: 0.5), named: "left \($0)")
                },
                try setup.rightTree.keys.sorted().filter {
                    try tc.draw(.bool(probability: 0.5), named: "right \($0)")
                }
            )
        }

        /// Returns the left files of the pairs that need a read which is not possible.
        ///
        /// - Parameter whole: The difference while all files can be read.
        func unreadable(in whole: DirectoryDifference) -> Set<String> {
            whole.common.union(whole.modified).filter { path in
                let other = whole.rightPath(for: path)
                // A comparison reads only files of the same size
                return (closed.left.contains(path) || closed.right.contains(other))
                    && trees.left[path]?.utf8.count == trees.right[other]?.utf8.count
            }
        }

        func remove() {
            try? TestHelpers.cleanupTestDirectory(sides.left)
            try? TestHelpers.cleanupTestDirectory(sides.right)
        }
    }

    @Test(.hegel(testCases: 200))
    func otherFilesAreCompared() async throws {
        try await property(reaching: ["an unreadable pair", "an unreadable pair with two names"]) {
            tc in
            let setup = try await Setup(tc)
            defer { setup.remove() }
            let mode = try tc.draw(
                .element(of: [IncludeOnlyInRight.all, .none, .leafFoldersOnly]), named: "mode")
            let whole = try await setup.sides.compare(
                PathPatterns(), mode, matchPrecision: setup.precision)
            let unreadable = setup.unreadable(in: whole)
            let partial = try await Closed.with(setup.closedFiles) {
                try await setup.sides.compare(
                    PathPatterns(), mode, matchPrecision: setup.precision)
            }

            #expect(partial.unreadableFiles == unreadable)
            #expect(partial.skipped == whole.skipped.union(unreadable))
            #expect(partial.common == whole.common.subtracting(unreadable))
            #expect(partial.modified == whole.modified.subtracting(unreadable))
            #expect(partial.onlyInLeft == whole.onlyInLeft)
            #expect(partial.onlyInRight == whole.onlyInRight)
            #expect(partial.matches == whole.matches)
            if !unreadable.isEmpty { try tc.event("an unreadable pair") }
            if unreadable.contains(where: { whole.matches[$0] != nil }) {
                try tc.event("an unreadable pair with two names")
            }
        }
    }

    @Test(.hegel(testCases: 200))
    func syncKeepsUnreadablePairs() async throws {
        try await property(reaching: ["an unreadable pair", "an unreadable pair with two names"]) {
            tc in
            let setup = try await Setup(tc)
            defer { setup.remove() }
            let deletions = try tc.draw(.bool(), named: "deletions")
            let twoWay = try tc.draw(.bool(), named: "twoWay")
            let whole = try await setup.sides.compare(
                PathPatterns(), deletions || twoWay ? .all : .none,
                matchPrecision: setup.precision)
            let unreadable = setup.unreadable(in: whole)

            let results = try await Closed.with(setup.closedFiles) {
                await TestHelpers.collect(
                    await directorySync(
                        left: setup.sides.leftPath, right: setup.sides.rightPath,
                        mode: twoWay ? .twoWay(conflictResolution: .keepLeft) : .oneWay,
                        deletions: deletions, ignore: Ignore(patterns: []),
                        matchPrecision: setup.precision))
            }

            let skipped = results.failedOperations.map(\.operation).filter { $0.type == .skip }
            #expect(Set(skipped.map(\.relativePath)) == unreadable)
            let after = (
                left: try Trees.read(setup.sides.left), right: try Trees.read(setup.sides.right)
            )
            for path in unreadable {
                let other = whole.rightPath(for: path)
                #expect(after.left[path] == setup.trees.left[path], "left \(path)")
                #expect(after.right[other] == setup.trees.right[other], "right \(other)")
                try tc.event("an unreadable pair")
                if path != other { try tc.event("an unreadable pair with two names") }
            }
        }
    }
}
