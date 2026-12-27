import Foundation
import Hegel
import HegelTesting
import Testing

@testable import FilesKit

/// A mirror replaces a right file whose name differs from the name of its left file. It must never
/// delete the old file before the new one is complete.
@Suite("Mirror replacements")
struct MirrorReplacementTests {
    struct Case: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let left: [String: String]
        let right: [String: String]
        /// The left files that cannot be read
        let unreadable: Set<String>
        /// The right files after the mirror
        let expected: [String: String]
        /// With 1.0, names that differ in letter case are a pair only if the volume ignores it
        let precision: Double
    }

    static let cases = [
        Case(
            testDescription: "Other letter case",
            left: ["Report.txt": "new content"], right: ["report.txt": "old"],
            unreadable: ["Report.txt"], expected: ["report.txt": "old"], precision: 0.8),
        Case(
            testDescription: "Other letter case of a folder",
            left: ["Docs/a.txt": "new content", "Docs/b.txt": "b"],
            right: ["docs/a.txt": "old", "docs/b.txt": "b"],
            unreadable: ["Docs/a.txt"],
            expected: Trees.caseInsensitive
                ? ["Docs/a.txt": "old", "Docs/b.txt": "b"]
                : ["docs/a.txt": "old", "Docs/b.txt": "b"],
            precision: 0.8),
        Case(
            testDescription: "Similar name",
            left: ["track01.flac": "new content"], right: ["track1.flac": "old"],
            unreadable: ["track01.flac"], expected: ["track1.flac": "old"], precision: 0.8),
        Case(
            testDescription: "The old file is where the new file needs a folder",
            left: ["track/track01": "new content"], right: ["track": "old"],
            unreadable: ["track/track01"], expected: ["track": "old"], precision: 0.5),
        Case(
            testDescription: "The new file is where the old file has its folder",
            left: ["track": "new content"], right: ["track/track01": "old"],
            unreadable: ["track"], expected: ["track/track01": "old"], precision: 0.5),
        Case(
            testDescription: "Two pairs that block each other, and one copy fails",
            left: ["a1/bbbb1": "new content", "bbbb/aaaa1": "x"],
            right: ["a1": "o", "bbbb": "old"],
            unreadable: ["a1/bbbb1"], expected: ["a1": "o", "bbbb": "old"], precision: 0.4),
    ]

    @Test(
        "A failed copy keeps the old file",
        .enabled(if: getuid() != 0, "Permissions do not stop root"),
        arguments: cases)
    func failedCopy(_ example: Case) async throws {
        let (left, right) = try directories(example)
        defer { remove(left, right) }
        for path in example.unreadable {
            try setPermissions(0o000, of: path, in: left)
        }

        let results = await mirror(left, right, precision: example.precision)

        #expect(try Trees.read(right) == example.expected)
        #expect(
            Trees.spellings(try Trees.read(right).keys.map { $0 })
                == Trees.spellings(Array(example.expected.keys)))
        #expect(try TestHelpers.leftoverTempFiles(in: right).isEmpty)
        // The old file that stays has a result with the reason
        let kept = results.compactMap { result -> String? in
            guard case .failure(let failure) = result, failure.operation.type == .delete else {
                return nil
            }
            return failure.localizedDescription
        }
        #expect(!kept.isEmpty)
        #expect(kept.allSatisfy { $0.contains("copy of") }, "\(kept)")
    }

    @Test("A mirror replaces the old files if all copies succeed", arguments: cases)
    func successfulCopy(_ example: Case) async throws {
        let (left, right) = try directories(example)
        defer { remove(left, right) }

        let results = await mirror(left, right, precision: example.precision)

        #expect(results.failed == 0)
        #expect(try Trees.read(right) == example.left)
        #expect(
            Trees.spellings(try Trees.read(right).keys.map { $0 })
                == Trees.spellings(Array(example.left.keys)))
        #expect(try TestHelpers.leftoverTempFiles(in: right).isEmpty)
    }

    /// With any left files that cannot be read, each right file that has a partner is still there,
    /// or its partner is. A mirror once deleted the right file first.
    @Test(.hegel(testCases: 300), .enabled(if: getuid() != 0, "Permissions do not stop root"))
    func noPairIsLost() async throws {
        try await property(reaching: ["an old file stayed", "a pair was replaced"]) { tc in
            let trees = try tc.draw(
                .oneOf(
                    Trees.pair(clashes: true), DirectoryDifferenceProperties.similarTrees,
                    DirectoryDifferenceProperties.renamedTrees),
                named: "trees")
            let precision = try tc.draw(
                .oneOf(DirectoryDifferenceProperties.matchPrecision, .double(in: 0.3...0.95)),
                named: "matchPrecision")
            let setup = try DirectorySyncProperties.setUp(trees, tc)
            defer {
                for path in setup.leftTree.keys {
                    try? setPermissions(0o600, of: path, in: setup.left)
                }
                setup.remove()
            }
            let unreadable = try setup.leftTree.keys.sorted().filter { path in
                try tc.draw(.bool(probability: 0.4), named: "unreadable \(path)")
            }
            let pairs = try await directoryDifference(
                left: setup.left.path(percentEncoded: false),
                right: setup.right.path(percentEncoded: false),
                ignore: Ignore(patterns: []), matchPrecision: precision
            ).get().matches.filter { left, right in left != right }
            for path in unreadable { try setPermissions(0o000, of: path, in: setup.left) }

            _ = await mirror(setup.left, setup.right, precision: precision)
            for path in unreadable { try setPermissions(0o600, of: path, in: setup.left) }

            // A folder can already have the letter case of the left side
            let after = try Trees.read(setup.right)
            let content = Dictionary(
                after.map { (Trees.key($0.key), $0.value) }, uniquingKeysWith: { first, _ in first }
            )
            for (left, right) in pairs {
                let isNew = content[Trees.key(left)] == setup.leftTree[left]
                let isOld = content[Trees.key(right)] == setup.rightTree[right]
                #expect(isNew || isOld, "\(left) for \(right): \(after)")
                if isOld, !isNew { try tc.event("an old file stayed") }
                if isNew, !isOld { try tc.event("a pair was replaced") }
            }
            #expect(try TestHelpers.leftoverTempFiles(in: setup.right).isEmpty)
        }
    }

    // MARK: - Helpers

    private func directories(_ example: Case) throws -> (left: URL, right: URL) {
        (
            try TestHelpers.createTestDirectory(files: example.left),
            try TestHelpers.createTestDirectory(files: example.right)
        )
    }

    private func remove(_ directories: URL...) {
        for directory in directories {
            try? TestHelpers.cleanupTestDirectory(directory)
        }
    }

    private func setPermissions(_ permissions: Int, of path: String, in directory: URL) throws {
        try FileManager.default.setAttributes(
            [.posixPermissions: permissions],
            ofItemAtPath: directory.appendingPathComponent(path).path(percentEncoded: false))
    }

    private func mirror(_ left: URL, _ right: URL, precision: Double) async -> [OperationResult] {
        await TestHelpers.collect(
            await directorySync(
                left: left.path(percentEncoded: false), right: right.path(percentEncoded: false),
                mode: .oneWay, deletions: true, ignore: Ignore(patterns: []),
                matchPrecision: precision))
    }
}
