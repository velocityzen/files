import Foundation
import HegelTesting
import Testing

@testable import FilesKit

// Helper extension to convert Result to throwing
extension Result where Success == DirectoryDifference, Failure == DirectoryDifferenceError {
    func unwrap() throws -> DirectoryDifference {
        switch self {
            case .success(let diff):
                return diff
            case .failure(let error):
                throw error
        }
    }
}

/// Test suite for directory difference functionality
@Suite("DirectoryDifference")
struct DirectoryDifferenceTests {

    // MARK: - Tests for Identical Directories

    @Test("Identical empty directories")
    func identicalEmptyDirectories() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [:])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.isEmpty)
        #expect(diff.common.isEmpty)
    }

    @Test("Identical directories with same files")
    func identicalDirectoriesWithFiles() async throws {
        let files = [
            "file1.txt": "content1",
            "file2.txt": "content2",
            "file3.txt": "content3",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: files)
        let rightDir = try TestHelpers.createTestDirectory(files: files)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.isEmpty)
        #expect(diff.common.count == 3)
        #expect(diff.common.contains("file1.txt"))
        #expect(diff.common.contains("file2.txt"))
        #expect(diff.common.contains("file3.txt"))
    }

    // MARK: - Tests for Files Only in One Directory

    @Test("Files only in left directory")
    func filesOnlyInLeft() async throws {
        let leftFiles = [
            "left1.txt": "content",
            "left2.txt": "content",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.count == 2)
        #expect(diff.onlyInLeft.contains("left1.txt"))
        #expect(diff.onlyInLeft.contains("left2.txt"))
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.isEmpty)
        #expect(diff.common.isEmpty)
    }

    @Test("Files only in right directory")
    func filesOnlyInRight() async throws {
        let leftFiles: [String: String] = [:]
        let rightFiles = [
            "right1.txt": "content",
            "right2.txt": "content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.count == 2)
        #expect(diff.onlyInRight.contains("right1.txt"))
        #expect(diff.onlyInRight.contains("right2.txt"))
        #expect(diff.modified.isEmpty)
        #expect(diff.common.isEmpty)
    }

    @Test("Mixed files in both directories")
    func mixedFiles() async throws {
        let leftFiles = [
            "common.txt": "same content",
            "left_only.txt": "left content",
        ]
        let rightFiles = [
            "common.txt": "same content",
            "right_only.txt": "right content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.count == 1)
        #expect(diff.onlyInLeft.contains("left_only.txt"))
        #expect(diff.onlyInRight.count == 1)
        #expect(diff.onlyInRight.contains("right_only.txt"))
        #expect(diff.modified.isEmpty)
        #expect(diff.common.count == 1)
        #expect(diff.common.contains("common.txt"))
    }

    // MARK: - Tests for Modified Files

    @Test("Modified files with different content")
    func modifiedFilesDifferentContent() async throws {
        let leftFiles = [
            "modified.txt": "version 1"
        ]
        let rightFiles = [
            "modified.txt": "version 2"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.count == 1)
        #expect(diff.modified.contains("modified.txt"))
        #expect(diff.common.isEmpty)
    }

    @Test("Multiple modified files")
    func multipleModifiedFiles() async throws {
        let leftFiles = [
            "file1.txt": "left version 1",
            "file2.txt": "left version 2",
            "same.txt": "identical",
        ]
        let rightFiles = [
            "file1.txt": "right version 1",
            "file2.txt": "right version 2",
            "same.txt": "identical",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.count == 2)
        #expect(diff.modified.contains("file1.txt"))
        #expect(diff.modified.contains("file2.txt"))
        #expect(diff.common.count == 1)
        #expect(diff.common.contains("same.txt"))
    }

    @Test(
        "Every read limit finds the same files in every mode; below 1 reads one at a time",
        arguments: [-1, 0, 1, 3, 64])
    func readLimits(concurrentReads: Int) async throws {
        // More pairs than most limits. The changed files keep their size, so their contents
        // are read.
        let names = (0..<10).map { "file\($0).txt" }
        let leftFiles = Dictionary(uniqueKeysWithValues: names.map { ($0, "same \($0)") })
        var rightFiles = leftFiles
        rightFiles["file2.txt"] = "SAME file2.txt"
        rightFiles["file7.txt"] = "SAME file7.txt"
        rightFiles["file9.txt"] = nil

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        for mode in [IncludeOnlyInRight.all, .none, .leafFoldersOnly] {
            let diff = try await directoryDifference(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                includeOnlyInRight: mode,
                ignore: Ignore(),
                concurrentReads: concurrentReads
            ).unwrap()

            #expect(diff.modified == ["file2.txt", "file7.txt"])
            #expect(diff.onlyInLeft == ["file9.txt"])
            #expect(diff.common == Set(names).subtracting(["file2.txt", "file7.txt", "file9.txt"]))
        }
    }

    @Test("Modified files detected by size difference")
    func modifiedFilesDetectedBySize() async throws {
        let leftFiles = [
            "file.txt": "short"
        ]
        let rightFiles = [
            "file.txt": "much longer content here"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.modified.count == 1)
        #expect(diff.modified.contains("file.txt"))
    }

    // MARK: - Tests for Recursive vs Non-Recursive

    @Test("Recursive scan finds subdirectory files")
    func recursiveScan() async throws {
        let leftFiles = [
            "root.txt": "content",
            "subdir/nested.txt": "nested content",
        ]
        let rightFiles = [
            "root.txt": "content",
            "subdir/nested.txt": "nested content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            recursive: true
        ).unwrap()

        #expect(diff.common.count == 2)
        #expect(diff.common.contains("root.txt"))
        #expect(diff.common.contains("subdir/nested.txt"))
    }

    @Test("Non-recursive scan ignores subdirectories")
    func nonRecursiveScan() async throws {
        let leftFiles = [
            "root.txt": "content",
            "subdir/nested.txt": "nested content",
        ]
        let rightFiles = [
            "root.txt": "content",
            "subdir/nested.txt": "nested content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            recursive: false
        ).unwrap()

        #expect(diff.common.count == 1)
        #expect(diff.common.contains("root.txt"))
        #expect(!diff.common.contains("subdir/nested.txt"))
    }

    @Test("Deep nested directory structure")
    func deepNestedStructure() async throws {
        let leftFiles = [
            "a/b/c/d/deep.txt": "deep content"
        ]
        let rightFiles = [
            "a/b/c/d/deep.txt": "deep content"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            recursive: true
        ).unwrap()

        #expect(diff.common.count == 1)
        #expect(diff.common.contains("a/b/c/d/deep.txt"))
    }

    // MARK: - Tests for Error Handling

    @Test("Invalid left directory throws error")
    func invalidLeftDirectory() async throws {
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        await #expect(throws: DirectoryDifferenceError.self) {
            _ = try await directoryDifference(
                left: "/nonexistent/path/12345",
                right: rightDir.path(percentEncoded: false)
            ).unwrap()
        }
    }

    @Test("Invalid right directory throws error")
    func invalidRightDirectory() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
        }

        await #expect(throws: DirectoryDifferenceError.self) {
            _ = try await directoryDifference(
                left: leftDir.path(percentEncoded: false),
                right: "/nonexistent/path/12345"
            ).unwrap()
        }
    }

    @Test("Both directories invalid throws error")
    func bothDirectoriesInvalid() async throws {
        await #expect(throws: DirectoryDifferenceError.self) {
            _ = try await directoryDifference(
                left: "/nonexistent/left/12345",
                right: "/nonexistent/right/12345"
            ).unwrap()
        }
    }

    @Test("File path instead of directory throws error")
    func filePathInsteadOfDirectory() async throws {
        let dir = try TestHelpers.createTestDirectory(files: ["file.txt": "content"])
        let filePath = dir.appendingPathComponent("file.txt").path(percentEncoded: false)

        defer {
            try? TestHelpers.cleanupTestDirectory(dir)
        }

        await #expect(throws: DirectoryDifferenceError.self) {
            _ = try await directoryDifference(
                left: filePath,
                right: dir.path(percentEncoded: false)
            ).unwrap()
        }
    }

    // MARK: - Tests for Complex Scenarios

    @Test("Complete diff scenario with all difference types")
    func completeDiffScenario() async throws {
        let leftFiles = [
            "common_unchanged.txt": "same",
            "common_modified.txt": "left version",
            "left_only_1.txt": "left",
            "left_only_2.txt": "left",
            "subdir/nested_common.txt": "same",
        ]
        let rightFiles = [
            "common_unchanged.txt": "same",
            "common_modified.txt": "right version",
            "right_only_1.txt": "right",
            "right_only_2.txt": "right",
            "subdir/nested_common.txt": "same",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.onlyInLeft.count == 2)
        #expect(diff.onlyInLeft.contains("left_only_1.txt"))
        #expect(diff.onlyInLeft.contains("left_only_2.txt"))

        #expect(diff.onlyInRight.count == 2)
        #expect(diff.onlyInRight.contains("right_only_1.txt"))
        #expect(diff.onlyInRight.contains("right_only_2.txt"))

        #expect(diff.modified.count == 1)
        #expect(diff.modified.contains("common_modified.txt"))

        #expect(diff.common.count == 2)
        #expect(diff.common.contains("common_unchanged.txt"))
        #expect(diff.common.contains("subdir/nested_common.txt"))
    }

    @Test("Empty files are detected as identical")
    func emptyFilesIdentical() async throws {
        let leftFiles = [
            "empty.txt": ""
        ]
        let rightFiles = [
            "empty.txt": ""
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.common.count == 1)
        #expect(diff.common.contains("empty.txt"))
        #expect(diff.modified.isEmpty)
    }

    @Test("Large number of files")
    func largeNumberOfFiles() async throws {
        var leftFiles: [String: String] = [:]
        var rightFiles: [String: String] = [:]

        // Create 100 identical files
        for i in 0..<100 {
            leftFiles["file\(i).txt"] = "content \(i)"
            rightFiles["file\(i).txt"] = "content \(i)"
        }

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        ).unwrap()

        #expect(diff.common.count == 100)
        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.isEmpty)
    }

    // MARK: - Fuzzy Matching Tests

    @Test("Fuzzy matching: files with typos recognized as modified")
    func fuzzyMatchingTypos() async throws {
        let leftFiles = [
            "report.txt": "content A",
            "document.txt": "content B",
        ]
        let rightFiles = [
            "reprot.txt": "content X",  // typo of report.txt
            "documnet.txt": "content Y",  // typo of document.txt
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let result = await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8
        )

        let diff = try result.unwrap()

        // Files should be recognized as modified (fuzzy matched)
        #expect(diff.modified.count == 2)
        #expect(diff.modified.contains("report.txt"))
        #expect(diff.modified.contains("document.txt"))
        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.common.isEmpty)
    }

    @Test("Fuzzy matching: exact match preferred over fuzzy")
    func fuzzyMatchingPreferExact() async throws {
        let leftFiles = [
            "file.txt": "exact content"
        ]
        let rightFiles = [
            "file.txt": "exact content",
            "flie.txt": "typo content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let result = await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8
        )

        let diff = try result.unwrap()

        // Should match exact file, typo file is only in right
        #expect(diff.common.contains("file.txt"))
        #expect(diff.onlyInRight.contains("flie.txt"))
        #expect(diff.modified.isEmpty)
        #expect(diff.onlyInLeft.isEmpty)
    }

    @Test("Fuzzy matching: disabled by default (matchPrecision = 1.0)")
    func fuzzyMatchingDisabledByDefault() async throws {
        let leftFiles = [
            "report.txt": "content A"
        ]
        let rightFiles = [
            "reprot.txt": "content B"  // typo
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        // Don't specify matchPrecision (defaults to 1.0)
        let result = await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false)
        )

        let diff = try result.unwrap()

        // Files should be treated as separate
        #expect(diff.onlyInLeft.contains("report.txt"))
        #expect(diff.onlyInRight.contains("reprot.txt"))
        #expect(diff.common.isEmpty)
        #expect(diff.modified.isEmpty)
    }

    @Test("Fuzzy matching: no match below threshold")
    func fuzzyMatchingBelowThreshold() async throws {
        let leftFiles = [
            "abc.txt": "content"
        ]
        let rightFiles = [
            "xyz.txt": "content"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let result = await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.9  // High threshold - these won't match
        )

        let diff = try result.unwrap()

        // Files should be treated as separate
        #expect(diff.onlyInLeft.contains("abc.txt"))
        #expect(diff.onlyInRight.contains("xyz.txt"))
        #expect(diff.common.isEmpty)
        #expect(diff.modified.isEmpty)
    }

    @Test("Fuzzy matching: multiple files with mixed matches")
    func fuzzyMatchingMixedScenario() async throws {
        let leftFiles = [
            "exact.txt": "content",
            "report.txt": "report A",
            "unique.txt": "unique",
        ]
        let rightFiles = [
            "exact.txt": "content",  // exact match
            "reprot.txt": "report B",  // fuzzy match to report.txt
            "different.txt": "diff",  // only in right
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let result = await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8
        )

        let diff = try result.unwrap()

        #expect(diff.common.contains("exact.txt"))
        #expect(diff.modified.contains("report.txt"))
        #expect(diff.onlyInLeft.contains("unique.txt"))
        #expect(diff.onlyInRight.contains("different.txt"))
    }

    @Test("Fuzzy matching: works with nested paths")
    func fuzzyMatchingNestedPaths() async throws {
        let leftFiles = [
            "dir/report.txt": "content A",
            "dir/document.txt": "content B",
        ]
        let rightFiles = [
            "dir/reprot.txt": "content X",
            "dir/documnet.txt": "content Y",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let result = await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8
        )

        let diff = try result.unwrap()

        // Should fuzzy match based on filename, not full path
        #expect(diff.modified.count == 2)
        #expect(diff.modified.contains("dir/report.txt"))
        #expect(diff.modified.contains("dir/document.txt"))
    }

    @Test("Fuzzy matching: one-to-one mapping (no duplicate matches)")
    func fuzzyMatchingOneToOne() async throws {
        let leftFiles = [
            "file1.txt": "content A",
            "file2.txt": "content B",
        ]
        let rightFiles = [
            "flie1.txt": "content X"  // Similar to file1.txt but not file2.txt
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let result = await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8
        )

        let diff = try result.unwrap()

        // file1.txt should match flie1.txt, file2.txt has no match
        // However, due to set iteration order being non-deterministic, we can't guarantee which one
        // matches So we just verify that only one matches and one doesn't
        let totalMatches = diff.modified.count + diff.common.count
        #expect(totalMatches <= 1)  // At most one fuzzy match
        #expect(diff.onlyInLeft.count >= 1)  // At least one file didn't match
    }

    /// The left's name and the right's, in two Unicode forms
    static let unicodePairs = [
        ["\u{E9}", "e\u{301}"], ["e\u{301}", "\u{E9}"], ["f\u{E9}/\u{E9}", "fe\u{301}/e\u{301}"],
    ]

    /// A right file in the other Unicode form is the left's file in every mode, and is read
    /// by its own spelling. macOS finds it by either form. A volume that keeps the forms
    /// apart, as on Linux, finds it only by a look-up in the other form: without that, the
    /// modes that look each left file up took it as only in the left.
    @Test(
        "A right file in the other Unicode form is the left's file",
        arguments: [IncludeOnlyInRight.none, .leafFoldersOnly, .all], unicodePairs)
    func otherUnicodeFormIsTheLeftsFile(mode: IncludeOnlyInRight, names: [String]) async throws {
        let left = try Trees.write([names[0]: "1"])
        let right = try Trees.write([names[1]: "2"])
        defer {
            try? TestHelpers.cleanupTestDirectory(left)
            try? TestHelpers.cleanupTestDirectory(right)
        }

        let diff = try await directoryDifference(
            left: left.path(percentEncoded: false), right: right.path(percentEncoded: false),
            includeOnlyInRight: mode
        ).get()

        #expect(diff.modified.count == 1)
        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        let onDisk = try #require(try Trees.read(right).keys.first)
        #expect(Trees.spelled(diff.rightPath(for: names[0])) == Trees.spelled(onDisk))
    }
}

// MARK: - JSON Comparison Tests

@Suite("JSON Comparison")
struct JSONComparisonTests {

    @Test("Identical JSON comparison results")
    func identicalJSONResults() async throws {
        let comparisonResult = DirectoryDifference(
            onlyInLeft: ["file1.txt", "file2.txt"],
            onlyInRight: ["file3.txt"],
            common: ["file5.txt", "file6.txt"],
            modified: ["file4.txt"]
        )

        let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(
            left: comparisonResult,
            right: comparisonResult
        )

        defer {
            try? FileManager.default.removeItem(atPath: leftFile)
            try? FileManager.default.removeItem(atPath: rightFile)
        }

        let diff = try await compareSnapshots(left: leftFile, right: rightFile)

        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.isEmpty)
        #expect(diff.common.count == 6)  // All files should have same status
        #expect(!diff.hasDifferences)
    }

    @Test("Files added to comparison")
    func filesAddedToComparison() async throws {
        let leftResult = DirectoryDifference(
            onlyInLeft: ["file1.txt"],
            onlyInRight: ["file2.txt"],
            common: ["file3.txt"],
            modified: []
        )

        let rightResult = DirectoryDifference(
            onlyInLeft: ["file1.txt"],
            onlyInRight: ["file2.txt"],
            common: ["file3.txt", "file4.txt"],  // file4.txt added
            modified: []
        )

        let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(
            left: leftResult,
            right: rightResult
        )

        defer {
            try? FileManager.default.removeItem(atPath: leftFile)
            try? FileManager.default.removeItem(atPath: rightFile)
        }

        let diff = try await compareSnapshots(left: leftFile, right: rightFile)

        #expect(diff.onlyInRight.contains("file4.txt"))
        #expect(diff.hasDifferences)
    }

    @Test("Files removed from comparison")
    func filesRemovedFromComparison() async throws {
        let leftResult = DirectoryDifference(
            onlyInLeft: ["file1.txt"],
            onlyInRight: ["file2.txt"],
            common: ["file4.txt"],
            modified: ["file3.txt"]
        )

        let rightResult = DirectoryDifference(
            onlyInLeft: ["file1.txt"],
            onlyInRight: ["file2.txt"],
            common: [],  // file4.txt removed
            modified: []  // file3.txt removed
        )

        let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(
            left: leftResult,
            right: rightResult
        )

        defer {
            try? FileManager.default.removeItem(atPath: leftFile)
            try? FileManager.default.removeItem(atPath: rightFile)
        }

        let diff = try await compareSnapshots(left: leftFile, right: rightFile)

        #expect(diff.onlyInLeft.contains("file3.txt"))
        #expect(diff.onlyInLeft.contains("file4.txt"))
        #expect(diff.hasDifferences)
    }

    @Test("File status changed between comparisons")
    func fileStatusChanged() async throws {
        let leftResult = DirectoryDifference(
            onlyInLeft: [],
            onlyInRight: [],
            common: ["file2.txt"],  // file2 was common
            modified: ["file1.txt"]  // file1 was modified
        )

        let rightResult = DirectoryDifference(
            onlyInLeft: [],
            onlyInRight: [],
            common: ["file1.txt", "file2.txt"],  // file1 now common
            modified: []
        )

        let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(
            left: leftResult,
            right: rightResult
        )

        defer {
            try? FileManager.default.removeItem(atPath: leftFile)
            try? FileManager.default.removeItem(atPath: rightFile)
        }

        let diff = try await compareSnapshots(left: leftFile, right: rightFile)

        #expect(diff.modified.contains("file1.txt"))  // Status changed
        #expect(diff.common.contains("file2.txt"))  // Status unchanged
        #expect(diff.hasDifferences)
    }

    @Test("Multiple status changes")
    func multipleStatusChanges() async throws {
        let leftResult = DirectoryDifference(
            onlyInLeft: ["file1.txt"],
            onlyInRight: [],
            common: ["file3.txt"],
            modified: ["file2.txt"]
        )

        let rightResult = DirectoryDifference(
            onlyInLeft: [],
            onlyInRight: ["file1.txt"],  // file1 moved from left to right
            common: ["file2.txt"],  // file2 became common
            modified: ["file3.txt"]  // file3 became modified
        )

        let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(
            left: leftResult,
            right: rightResult
        )

        defer {
            try? FileManager.default.removeItem(atPath: leftFile)
            try? FileManager.default.removeItem(atPath: rightFile)
        }

        let diff = try await compareSnapshots(left: leftFile, right: rightFile)

        #expect(diff.modified.contains("file1.txt"))
        #expect(diff.modified.contains("file2.txt"))
        #expect(diff.modified.contains("file3.txt"))
        #expect(diff.hasDifferences)
    }

    @Test("Invalid JSON file throws error")
    func invalidJSONFile() async throws {
        let tempDir = TestHelpers.temporaryDirectory
        let invalidFile = tempDir.appendingPathComponent(UUID().uuidString + ".json")
        let validResult = DirectoryDifference(
            onlyInLeft: [],
            onlyInRight: [],
            common: [],
            modified: []
        )

        // Create invalid JSON
        try "{ invalid json }".write(to: invalidFile, atomically: true, encoding: .utf8)

        let validFile = try TestHelpers.createJSONFile(diff: validResult)

        defer {
            try? FileManager.default.removeItem(at: invalidFile)
            try? FileManager.default.removeItem(atPath: validFile)
        }

        await #expect(throws: DirectoryDifferenceError.self) {
            _ = try await compareSnapshots(
                left: invalidFile.path(percentEncoded: false),
                right: validFile
            )
        }
    }

    @Test("Nonexistent JSON file throws error")
    func nonexistentJSONFile() async throws {
        let validResult = DirectoryDifference(
            onlyInLeft: [],
            onlyInRight: [],
            common: [],
            modified: []
        )

        let validFile = try TestHelpers.createJSONFile(diff: validResult)

        defer {
            try? FileManager.default.removeItem(atPath: validFile)
        }

        await #expect(throws: DirectoryDifferenceError.self) {
            _ = try await compareSnapshots(
                left: "/nonexistent/file.json",
                right: validFile
            )
        }
    }

    @Test("Empty comparison results")
    func emptyComparisonResults() async throws {
        let emptyResult = DirectoryDifference(
            onlyInLeft: [],
            onlyInRight: [],
            common: [],
            modified: []
        )

        let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(
            left: emptyResult,
            right: emptyResult
        )

        defer {
            try? FileManager.default.removeItem(atPath: leftFile)
            try? FileManager.default.removeItem(atPath: rightFile)
        }

        let diff = try await compareSnapshots(left: leftFile, right: rightFile)

        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.modified.isEmpty)
        #expect(diff.common.isEmpty)
        #expect(!diff.hasDifferences)
    }

    // MARK: - Tests for .leafFoldersOnly

    @Test(".leafFoldersOnly: finds files only in right leaf directories")
    func leafFoldersOnlyInRight() async throws {
        let leftFiles = [
            "root.txt": "content",
            "folder1/file1.txt": "content1",
            "folder1/subfolder/file2.txt": "content2",  // Not a leaf - has subdirs
            "folder1/subfolder/leaf/file3.txt": "content3",  // Leaf directory
            "folder2/leaf/file4.txt": "content4",  // Leaf directory
        ]

        let rightFiles = [
            "root.txt": "content",
            "folder1/file1.txt": "content1",
            "folder1/subfolder/file2.txt": "content2",
            "folder1/subfolder/leaf/file3.txt": "content3",
            "folder2/leaf/file4.txt": "content4",

            "folder1/subfolder/leaf/extra.txt": "extra",  // Only in right, in leaf dir
            "folder2/leaf/another.txt": "another",  // Only in right, in leaf dir
            "folder2/notleaf/ignored.txt": "ignored",  // Not in a left leaf dir
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            includeOnlyInRight: .leafFoldersOnly
        ).unwrap()

        // Should find files only in right leaf directories
        #expect(diff.onlyInRight.contains("folder1/subfolder/leaf/extra.txt"))
        #expect(diff.onlyInRight.contains("folder2/leaf/another.txt"))
        #expect(diff.onlyInRight.count == 2)

        // Should NOT include files in non-leaf directories
        #expect(!diff.onlyInRight.contains("folder2/notleaf/ignored.txt"))

        // Common files should include those in leaf dirs
        #expect(diff.common.contains("folder1/subfolder/leaf/file3.txt"))
        #expect(diff.common.contains("folder2/leaf/file4.txt"))
    }

    @Test(".leafFoldersOnly: detects modified files in leaf directories")
    func leafFoldersModifiedFiles() async throws {
        let leftFiles = [
            "leaf1/file1.txt": "original",
            "leaf1/file2.txt": "same",
            "parent/leaf2/file3.txt": "original",
        ]

        let rightFiles = [
            "leaf1/file1.txt": "modified",  // Modified in leaf dir
            "leaf1/file2.txt": "same",
            "parent/leaf2/file3.txt": "modified",  // Modified in leaf dir
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            includeOnlyInRight: .leafFoldersOnly
        ).unwrap()

        // Should detect modified files in leaf directories
        #expect(diff.modified.contains("leaf1/file1.txt"))
        #expect(diff.modified.contains("parent/leaf2/file3.txt"))
        #expect(diff.modified.count == 2)

        // Should have common file that wasn't modified
        #expect(diff.common.contains("leaf1/file2.txt"))
    }

    @Test(".leafFoldersOnly: ignores non-leaf directories on right")
    func leafFoldersIgnoresNonLeafDirs() async throws {
        let leftFiles = [
            "leafdir/file1.txt": "content",
            "parent/child/file2.txt": "content",  // parent/child is leaf
        ]

        let rightFiles = [
            "leafdir/file1.txt": "content",
            "leafdir/extra.txt": "extra",  // In leaf dir - should be included
            "parent/child/file2.txt": "content",
            "parent/file3.txt": "parent",  // In non-leaf dir (parent has child subdir)
            "newdir/subdir/file4.txt": "new",  // Completely new path, not a left leaf
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            includeOnlyInRight: .leafFoldersOnly
        ).unwrap()

        // Should include files in left's leaf directories
        #expect(diff.onlyInRight.contains("leafdir/extra.txt"))

        // Should NOT include files in non-leaf directories or new paths
        #expect(!diff.onlyInRight.contains("parent/file3.txt"))
        #expect(!diff.onlyInRight.contains("newdir/subdir/file4.txt"))
    }

    @Test(".leafFoldersOnly: works with empty right leaf directories")
    func leafFoldersEmptyRightLeafDirs() async throws {
        let leftFiles = [
            "leaf1/file1.txt": "content",
            "leaf2/file2.txt": "content",
        ]

        let rightFiles = [
            "leaf1/file1.txt": "content"
                // leaf2 doesn't exist on right
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            includeOnlyInRight: .leafFoldersOnly
        ).unwrap()

        // leaf2/file2.txt is only in left, not in common
        #expect(diff.onlyInLeft.contains("leaf2/file2.txt"))
        #expect(diff.onlyInRight.isEmpty)
        #expect(diff.common.contains("leaf1/file1.txt"))
    }

    @Test(".leafFoldersOnly: complex nested structure")
    func leafFoldersComplexNested() async throws {
        let leftFiles = [
            "a/b/c/d/file1.txt": "content",  // d is leaf
            "a/b/e/file2.txt": "content",  // e is leaf
            "a/f/file3.txt": "content",  // f is leaf
            "root.txt": "content",
        ]

        let rightFiles = [
            "a/b/c/d/file1.txt": "content",
            "a/b/c/d/extra1.txt": "extra1",  // In leaf dir d
            "a/b/e/file2.txt": "modified",  // Modified in leaf dir e
            "a/b/e/extra2.txt": "extra2",  // In leaf dir e
            "a/f/file3.txt": "content",
            "a/g/file4.txt": "notleaf",  // g is not a left leaf dir
            "root.txt": "content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            includeOnlyInRight: .leafFoldersOnly
        ).unwrap()

        // Should find extra files in left's leaf directories
        #expect(diff.onlyInRight.contains("a/b/c/d/extra1.txt"))
        #expect(diff.onlyInRight.contains("a/b/e/extra2.txt"))
        #expect(diff.onlyInRight.count == 2)

        // Should detect modified file in leaf directory
        #expect(diff.modified.contains("a/b/e/file2.txt"))

        // Should NOT include file in non-left-leaf directory
        #expect(!diff.onlyInRight.contains("a/g/file4.txt"))

        // Common files in leaf directories
        #expect(diff.common.contains("a/b/c/d/file1.txt"))
        #expect(diff.common.contains("a/f/file3.txt"))
    }
}

// MARK: - Fuzzy Size Matching Tests

@Suite("Fuzzy Size Matching")
struct FuzzySizeMatchingTests {
    @Test("Fuzzy-matched files with similar sizes treated as common")
    func similarSizesTreatedAsCommon() async throws {
        let leftFiles = ["report.txt": String(repeating: "a", count: 100)]
        let rightFiles = ["reprot.txt": String(repeating: "b", count: 110)]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8,
            sizeTolerance: 0.2
        ).unwrap()

        #expect(diff.common.contains("report.txt"))
        #expect(diff.onlyInLeft.isEmpty)
        #expect(diff.modified.isEmpty)
    }

    @Test("Fuzzy-matched files with very different sizes treated as modified")
    func differentSizesTreatedAsModified() async throws {
        let leftFiles = ["report.txt": String(repeating: "a", count: 100)]
        let rightFiles = ["reprot.txt": String(repeating: "b", count: 500)]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8,
            sizeTolerance: 0.2
        ).unwrap()

        #expect(diff.modified.contains("report.txt"))
        #expect(diff.common.isEmpty)
    }

    @Test("Default sizeTolerance uses exact content comparison")
    func defaultSizeToleranceUsesExactComparison() async throws {
        let leftFiles = ["report.txt": "same content"]
        let rightFiles = ["reprot.txt": "same content"]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        // With sizeTolerance 0.0 (default), uses exact byte comparison
        // Same content → common
        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8
        ).unwrap()

        #expect(diff.common.contains("report.txt"))
    }

    @Test("Default sizeTolerance detects different content as modified")
    func defaultSizeToleranceDetectsDifferences() async throws {
        let leftFiles = ["report.txt": "content A"]
        let rightFiles = ["reprot.txt": "content B"]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8
        ).unwrap()

        #expect(diff.modified.contains("report.txt"))
    }

    @Test("Both empty files with size tolerance treated as common")
    func emptyFilesWithSizeTolerance() async throws {
        let leftFiles = ["report.txt": ""]
        let rightFiles = ["reprot.txt": ""]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8,
            sizeTolerance: 0.2
        ).unwrap()

        #expect(diff.common.contains("report.txt"))
    }

    @Test("Identical sizes with size tolerance treated as common")
    func identicalSizesWithSizeTolerance() async throws {
        let leftFiles = ["report.txt": String(repeating: "a", count: 200)]
        let rightFiles = ["reprot.txt": String(repeating: "b", count: 200)]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8,
            sizeTolerance: 0.2
        ).unwrap()

        #expect(diff.common.contains("report.txt"))
    }

    @Test("Size tolerance does not affect exact name matches")
    func sizeToleranceDoesNotAffectExactMatches() async throws {
        let leftFiles = [
            "same.txt": "short",
            "report.txt": String(repeating: "a", count: 100),
        ]
        let rightFiles = [
            "same.txt": "much longer content here",
            "reprot.txt": String(repeating: "b", count: 110),
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let diff = try await directoryDifference(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            matchPrecision: 0.8,
            sizeTolerance: 0.5
        ).unwrap()

        // An exact match compares the content, which is different here
        #expect(diff.modified.contains("same.txt"))
        // A fuzzy match uses the size tolerance, and the sizes are similar here
        #expect(diff.common.contains("report.txt"))
    }
}

// MARK: - Properties

/// `directoryDifference` on generated trees against a model of the documented result: files
/// only on the left, only on the right, the same, and modified, by exact relative path.
@Suite("Directory difference properties", .hegel)
struct DirectoryDifferenceProperties {
    /// Reads below one at a time count as one, so every value gives the same answer
    static let concurrentReads = Gen.oneOf(
        Gen.element(of: [1, 4, 0, -3, 2, Int.max]), Gen.int(in: 1...64))

    static func difference(
        _ left: URL, _ right: URL, mode: IncludeOnlyInRight, recursive: Bool, ignore: Ignore,
        concurrentReads: Int
    ) async throws -> DirectoryDifference {
        try await directoryDifference(
            left: left.path(percentEncoded: false), right: right.path(percentEncoded: false),
            recursive: recursive, includeOnlyInRight: mode, ignore: ignore,
            concurrentReads: concurrentReads
        ).get()
    }

    /// The pairs, each side by its exact spelling
    static func spelled(_ pairs: [String: String]) -> Set<String> {
        Set(pairs.map { "\(Trees.spelled($0.key)) -> \(Trees.spelled($0.value))" })
    }

    /// A full comparison sorts every visible file by path: on one side only, or on both with
    /// the same or different contents. Two names the volume takes as one, such as `a` and `A`
    /// on a case-insensitive volume, are one file, paired in `matches`, and so are two names
    /// that differ only in Unicode form. Each side's files are listed by that side's own
    /// spelling. A file facing a folder is two different paths, and a folder that holds no
    /// file holds nothing to compare.
    @Test(.hegel(testCases: 200))
    func fullComparisonMatchesTheModel() async throws {
        let reach =
            ["only left", "only right", "same", "modified", "ignored a file"]
            + (Trees.caseInsensitive ? ["names differ only in case"] : [])
            + (Trees.unicodeForms.isEmpty ? [] : ["names differ only in Unicode form"])
        try await property(
            examples: [
                // `a` and `A` were two files, so a two-way sync failed on them every run
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["A": "1"]), "recursive": true,
                    "ignore": [String](), "concurrentReads": 1,
                ],
                // The two Unicode forms of a name were one file, by the left's spelling only
                [
                    "trees": Trees.Pair(left: ["\u{E9}": "1"], right: ["e\u{301}": "2"]),
                    "recursive": true,
                    "ignore": [String](), "concurrentReads": 1,
                ],
            ],
            reaching: reach
        ) { tc in
            // Some trees hold a name in two cases at the top, where no pattern for a folder
            // hides it
            let caseTwins = Trees.pair(clashes: true).map { pair in
                var pair = pair
                pair.left["Case.txt"] = "1"
                pair.right["case.TXT"] = "2"
                return pair
            }
            let trees = try tc.draw(.oneOf(Trees.pair(clashes: true), caseTwins), named: "trees")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let patterns = try tc.draw(Trees.ignorePatterns, named: "ignore")
            let concurrentReads = try tc.draw(Self.concurrentReads, named: "concurrentReads")
            let ignore = Ignore(patterns: patterns)

            let leftDirectory = try Trees.write(trees.left, folders: trees.leftFolders)
            let rightDirectory = try Trees.write(trees.right, folders: trees.rightFolders)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            let diff = try await Self.difference(
                leftDirectory, rightDirectory, mode: .all, recursive: recursive, ignore: ignore,
                concurrentReads: concurrentReads)

            // By the names on disk: a volume that ignores case puts "A/b" and "a/a" in one folder
            let left = Trees.visible(
                try Trees.read(leftDirectory), recursive: recursive, ignore: ignore)
            let right = Trees.visible(
                try Trees.read(rightDirectory), recursive: recursive, ignore: ignore)
            // The right's spelling of a name the left has in another Unicode form
            let respelled = Dictionary(
                uniqueKeysWithValues: left.keys.compactMap { name -> (String, String)? in
                    guard let other = right.keys.first(where: { $0 == name }),
                        Trees.spelled(other) != Trees.spelled(name)
                    else {
                        return nil
                    }
                    return (name, other)
                })
            // One volume holds one name for each key, so each file pairs with one at most
            let rightOnly = Dictionary(
                uniqueKeysWithValues: Set(right.keys).subtracting(left.keys).map {
                    (Trees.key($0), $0)
                })
            let pairs = Dictionary(
                uniqueKeysWithValues: Set(left.keys).subtracting(right.keys).compactMap { name in
                    rightOnly[Trees.key(name)].map { (name, $0) }
                }
            ).merging(respelled) { pair, _ in pair }
            let partner = { (name: String) in pairs[name] ?? (right[name] != nil ? name : nil) }

            #expect(diff.onlyInLeft == Set(left.keys.filter { partner($0) == nil }))
            #expect(
                diff.onlyInRight == Set(right.keys).subtracting(left.keys).subtracting(pairs.values)
            )
            #expect(
                diff.common
                    == Set(
                        left.keys.filter { name in
                            partner(name).map { right[$0] == left[name] } ?? false
                        }))
            #expect(
                diff.modified
                    == Set(
                        left.keys.filter { name in
                            partner(name).map { right[$0] != left[name] } ?? false
                        }))
            #expect(Self.spelled(diff.matches) == Self.spelled(pairs))
            #expect(
                Trees.spellings(diff.onlyInLeft.union(diff.common).union(diff.modified)).isSubset(
                    of: Trees.spellings(left.keys)))
            #expect(
                Trees.spellings(diff.onlyInRight.union(diff.matches.values)).isSubset(
                    of: Trees.spellings(right.keys)))
            if pairs.contains(where: { $0.key != $0.value }) {
                try tc.event("names differ only in case")
            }
            if !respelled.isEmpty { try tc.event("names differ only in Unicode form") }

            if !diff.onlyInLeft.isEmpty { try tc.event("only left") }
            if !diff.onlyInRight.isEmpty { try tc.event("only right") }
            if !diff.common.isEmpty { try tc.event("same") }
            if !diff.modified.isEmpty { try tc.event("modified") }
            if left.count < trees.left.count { try tc.event("ignored a file") }
        }
    }

    /// The leaf folders of these files: the folders that hold some of them and no folder
    static func leafFolders(_ files: some Collection<String>) -> Set<String> {
        let folders = Set(files.map { $0.parentPath })
        return folders.filter { folder in
            !folder.isEmpty && !folders.contains { $0.hasPrefix(folder + "/") }
        }
    }

    /// Whether a right path is in one of the left's leaf folders, as the volume names them
    static func inLeafFolders(_ path: String, _ leaves: Set<String>) -> Bool {
        let folder = path.parentPath
        return leaves.contains { Trees.sameOnVolume($0, folder) }
    }

    /// The comparisons that skip right-only files are optimizations: they find the same
    /// left-only, same and modified files as the full one, also for names the volume takes
    /// as one, whatever the settings, and pair the same names: each finds a left file on the
    /// right by the left's name, as the volume looks it up, and pairs it with the right's own
    /// spelling. The one that skips every right-only file reports none. The one for leaf
    /// folders reports the right-only files in the folders that hold the left's files and no
    /// folder, by the right's own names.
    @Test(.hegel(testCases: 200))
    func partialComparisonsAgreeWithTheFullOne() async throws {
        try await property(
            examples: [
                // A folder on the right where the left has a file was a modified file
                [
                    "clashes": true, "trees": Trees.Pair(left: ["a": "1"], right: ["a/b": "2"]),
                    "concurrentReads": 1,
                    "recursive": true, "ignore": [String](),
                ],
                // The full comparison found two files where the others found one
                [
                    "clashes": true, "trees": Trees.Pair(left: ["a": ""], right: ["A": ""]),
                    "concurrentReads": 1,
                    "recursive": true, "ignore": [String](),
                ],
                // The leaf folder `x` held `x/A`, which was also a right-only file
                [
                    "clashes": true, "trees": Trees.Pair(left: ["x/a": "1"], right: ["x/A": "2"]),
                    "concurrentReads": 1,
                    "recursive": true, "ignore": [String](),
                ],
                // The lookup of `x.txt/B` found the right's `x.txt/b`, which the full scan ignores
                [
                    "clashes": true,
                    "trees": Trees.Pair(left: ["x.txt/B": ""], right: ["x.txt/b": ""]),
                    "concurrentReads": 1, "recursive": true, "ignore": ["b"],
                ],
                // The leaf folder `A` was the right's `a`, which `a/` hides from the full scan, but
                // the leaf scan checked the pattern only against the file
                [
                    "clashes": true,
                    "trees": Trees.Pair(left: ["A/b": "", "a/a": ""], right: ["a/a": ""]),
                    "concurrentReads": 1, "recursive": true, "ignore": ["a/"],
                ],
            ],
            reaching: ["found right-only files in leaf folders"]
                + (Trees.takesNamesAsOne ? ["paired names"] : [])
        ) { tc in
            let clashes = try tc.draw(.bool(probability: 0.75), named: "clashes")
            let trees = try tc.draw(Trees.pair(clashes: clashes), named: "trees")
            let concurrentReads = try tc.draw(Self.concurrentReads, named: "concurrentReads")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let ignore = Ignore(patterns: try tc.draw(Trees.ignorePatterns, named: "ignore"))

            let leftDirectory = try Trees.write(trees.left, folders: trees.leftFolders)
            let rightDirectory = try Trees.write(trees.right, folders: trees.rightFolders)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            func difference(_ mode: IncludeOnlyInRight) async throws -> DirectoryDifference {
                try await Self.difference(
                    leftDirectory, rightDirectory, mode: mode, recursive: recursive, ignore: ignore,
                    concurrentReads: concurrentReads)
            }
            let full = try await difference(.all)
            let none = try await difference(.none)
            let leaves = try await difference(.leafFoldersOnly)

            #expect(none.onlyInLeft == full.onlyInLeft)
            #expect(none.common == full.common)
            #expect(none.modified == full.modified)
            #expect(none.onlyInRight.isEmpty)
            #expect(Self.spelled(none.matches) == Self.spelled(full.matches))

            #expect(leaves.onlyInLeft == full.onlyInLeft)
            #expect(leaves.common == full.common)
            #expect(leaves.modified == full.modified)
            let leafFolders = Self.leafFolders(
                Trees.visible(try Trees.read(leftDirectory), recursive: recursive, ignore: ignore)
                    .keys)
            let rightOnly = full.onlyInRight.filter { Self.inLeafFolders($0, leafFolders) }
            #expect(Trees.spellings(leaves.onlyInRight) == Trees.spellings(rightOnly))
            #expect(Self.spelled(leaves.matches) == Self.spelled(full.matches))
            if !leaves.onlyInRight.isEmpty {
                try tc.event("found right-only files in leaf folders")
            }
            if !none.matches.isEmpty { try tc.event("paired names") }
        }
    }

    /// Items that are neither files nor folders, such as symbolic links and named pipes, are
    /// skipped on both sides with everything at or inside them, also under another spelling
    /// that the volume takes as the same name: nothing is read through a link or from a
    /// pipe. A full comparison lists every one and sorts the remaining files as if they were
    /// not there, however loosely it pairs names. The other modes skip only items it skips.
    /// The one that skips right-only files agrees with it on the left's files, and so does
    /// the one for leaf folders with exact names. (A fuzzy leaf comparison pairs fewer files.)
    @Test(.hegel(testCases: 200))
    func specialItemsAreSkippedOnBothSides() async throws {
        try await property(
            examples: [
                // A dangling link on the right made the whole comparison fail
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: [:]),
                    "specials": [Trees.SpecialItem(right: true, path: "a", kind: .danglingLink)],
                    "precision": 1.0,
                ],
                // A link to a folder on the right was read as a folder of the left's files
                [
                    "trees": Trees.Pair(left: ["x/y.txt": "1"], right: [:]),
                    "specials": [Trees.SpecialItem(right: true, path: "x", kind: .linkToFolder)],
                    "precision": 1.0,
                ],
                // The left's `a` faced the right's link `A`, and was a left-only file
                [
                    "trees": Trees.Pair(left: ["a": ""], right: [:]),
                    "specials": [Trees.SpecialItem(right: true, path: "A", kind: .linkToFile)],
                    "precision": -0.5,
                ],
                // A link in a right folder that is listed, as it holds two of the left's
                // files: the listing tells the link from a file
                [
                    "trees": Trees.Pair(left: ["a/x": "1", "a/y": "1"], right: ["a/y": "1"]),
                    "specials": [Trees.SpecialItem(right: true, path: "a/x", kind: .linkToFile)],
                    "precision": 1.0,
                ],
            ],
            reaching: [
                "skipped on the left", "skipped on the right", "a file faced a skipped item",
            ]
                + (Trees.caseInsensitive ? ["an item faced a file under another spelling"] : [])
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let specials = try tc.draw(Trees.specials(near: trees), named: "specials")
            let precision = try tc.draw(Self.matchPrecision, named: "precision")
            let leftDirectory = try Trees.write(trees.left)
            let rightDirectory = try Trees.write(trees.right)
            let targets = TestHelpers.temporaryDirectory.appendingPathComponent(
                "targets-\(UUID().uuidString)")
            let placed = try Trees.place(
                specials, left: leftDirectory, right: rightDirectory, targets: targets)
            let skipped = Set(placed.map(\.path))
            let left = try Trees.read(leftDirectory).filter { !Trees.isAtOrInside($0.key, skipped) }
            let right = try Trees.read(rightDirectory).filter {
                !Trees.isAtOrInside($0.key, skipped)
            }
            // The same files, without the items
            let leftAlone = try Trees.write(left)
            let rightAlone = try Trees.write(right)
            defer {
                for directory in [leftDirectory, rightDirectory, targets, leftAlone, rightAlone] {
                    try? FileManager.default.removeItem(at: directory)
                }
            }

            func difference(_ left: URL, _ right: URL, _ mode: IncludeOnlyInRight) async throws
                -> DirectoryDifference
            {
                try await directoryDifference(
                    left: left.path(percentEncoded: false),
                    right: right.path(percentEncoded: false),
                    includeOnlyInRight: mode, ignore: Ignore(patterns: []),
                    matchPrecision: precision
                ).get()
            }
            let full = try await difference(leftDirectory, rightDirectory, .all)
            let alone = try await difference(leftAlone, rightAlone, .all)

            #expect(full.skipped == skipped)
            #expect(full.onlyInLeft == alone.onlyInLeft)
            #expect(full.onlyInRight == alone.onlyInRight)
            #expect(full.common == alone.common)
            #expect(full.modified == alone.modified)
            #expect(full.matches == alone.matches)
            for mode in [IncludeOnlyInRight.none, .leafFoldersOnly] {
                let diff = try await difference(leftDirectory, rightDirectory, mode)
                if mode == .none || precision >= 1 {
                    #expect(diff.onlyInLeft == full.onlyInLeft, "\(mode)")
                    #expect(diff.common == full.common, "\(mode)")
                    #expect(diff.modified == full.modified, "\(mode)")
                }
                #expect(
                    Set(diff.skipped.map(Trees.key)).isSubset(of: Set(full.skipped.map(Trees.key))),
                    "\(mode)")
                let listed = diff.onlyInLeft.union(diff.onlyInRight).union(diff.common).union(
                    diff.modified
                )
                .union(diff.matches.values)
                #expect(!listed.contains { Trees.isAtOrInside($0, skipped) }, "\(mode)")
            }

            if placed.contains(where: { !$0.right }) { try tc.event("skipped on the left") }
            if placed.contains(where: \.right) { try tc.event("skipped on the right") }
            // A file can't be at or inside an item on its own side, so this one is on the other
            let files =
                Array(try Trees.read(leftDirectory).keys)
                + Array(try Trees.read(rightDirectory).keys)
            if files.contains(where: { Trees.isAtOrInside($0, skipped) }) {
                try tc.event("a file faced a skipped item")
            }
            if placed.contains(where: { item in
                files.contains {
                    Trees.isAtOrInside($0, [item.path]) && $0 != item.path
                        && !$0.hasPrefix(item.path + "/")
                }
            }) {
                try tc.event("an item faced a file under another spelling")
            }
        }
    }

    static let matchPrecision = Gen.oneOf(
        Gen.element(of: [-0.5, 0, 0.5, 0.8, 1.0, 1.5]), Gen.double(in: 0...1))
    static let sizeTolerance = Gen.element(of: [0, 0.2, 0.5, 1.0, -1])
    static let mode = Gen.element(of: [IncludeOnlyInRight.all, .none, .leafFoldersOnly])

    /// Trees whose file names are often close but not equal, the way a renamed track is
    static let similarTrees: Gen<Trees.Pair> = Gen { tc in
        let file = Hegel.zip(
            Gen.element(of: ["", "a/", "b/"]),
            Gen.element(of: [
                "track01.flac", "track02.flac", "track_01.flac", "track1.flac", "song.flac",
            ])
        )
        .map { $0 + $1 }
        let content = Gen.element(of: ["", "1", "2", "12", "21", "123"])
        return Trees.Pair(
            left: Trees.build(try tc.draw(.array(of: Hegel.zip(file, content), count: 0...5))),
            right: Trees.build(try tc.draw(.array(of: Hegel.zip(file, content), count: 0...5))))
    }

    /// Trees whose right files are often the left's renamed, also only in case, with the same
    /// contents, other contents of the same size, or contents of another size
    static let renamedTrees: Gen<Trees.Pair> = Gen { tc in
        let left = try tc.draw(Self.similarTrees).left
        var right: [(String, String)] = []
        for (path, content) in left.sorted(by: { $0.key < $1.key })
        where try tc.draw(.bool(probability: 0.75)) {
            let folder = path.parentPath
            let name = try tc.draw(
                .element(of: [
                    "track01.flac", "track02.flac", "track_01.flac", "track1.flac", "song.flac",
                    (path as NSString).lastPathComponent.uppercased(),
                ]))
            let other = try tc.draw(
                .element(of: [content, String(repeating: "9", count: content.count), content + "9"])
            )
            right.append(((folder.isEmpty ? "" : folder + "/") + name, other))
        }
        return Trees.Pair(left: left, right: Trees.build(right))
    }

    /// Close names, and names the volume takes as one
    static let fuzzyTrees = Gen.oneOf(
        Self.similarTrees, Self.similarTrees, Trees.pair(clashes: true))

    static func name(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// Whether a pair joins two names the volume takes as one, rather than similar names
    static func namesake(_ left: String, _ right: String) -> Bool {
        Trees.key(left) == Trees.key(right)
    }

    /// With fuzzy matching, each left file is left-only, the same or modified, once. A pair
    /// joins two files that have no exact namesake, each in at most one pair: names the
    /// volume takes as one, whatever the precision, or names at least as similar as the
    /// precision asks. A precision of 1 or more pairs no other names. The full comparison
    /// accounts for each right file once, as right-only or as the right side of a left file,
    /// and the one that skips right-only files lists none. No left-only file is as similar
    /// as the precision asks to a right-only one: it would have been paired.
    @Test(.hegel(testCases: 300))
    func fuzzyComparisonsPairEachFileOnce() async throws {
        try await property(
            examples: [
                // The leaf folder scan never looked for the top-level `a` on the right, and
                // paired it with `b/a`
                [
                    "trees": Trees.Pair(left: ["a": "", "b/b": ""], right: ["a": "", "b/a": ""]),
                    "matchPrecision": -0.5, "sizeTolerance": 0.0,
                    "mode": IncludeOnlyInRight.leafFoldersOnly,
                ]
            ],
            reaching: ["paired", "paired across folders"]
                + (Trees.takesNamesAsOne ? ["paired names the volume takes as one"] : [])
        ) { tc in
            let trees = try tc.draw(Self.fuzzyTrees, named: "trees")
            let precision = try tc.draw(Self.matchPrecision, named: "matchPrecision")
            let tolerance = try tc.draw(Self.sizeTolerance, named: "sizeTolerance")
            let mode = try tc.draw(Self.mode, named: "mode")
            let leftDirectory = try Trees.write(trees.left, folders: trees.leftFolders)
            let rightDirectory = try Trees.write(trees.right, folders: trees.rightFolders)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            let left = Set(try Trees.read(leftDirectory).keys)
            let right = Set(try Trees.read(rightDirectory).keys)
            let (leftNames, rightNames) = (Trees.spellings(left), Trees.spellings(right))

            let diff = try await directoryDifference(
                left: leftDirectory.path(percentEncoded: false),
                right: rightDirectory.path(percentEncoded: false),
                includeOnlyInRight: mode, ignore: Ignore(patterns: []), matchPrecision: precision,
                sizeTolerance: tolerance
            ).get()

            let matched = diff.common.union(diff.modified)
            #expect(diff.onlyInLeft.union(matched) == left)
            #expect(diff.onlyInLeft.count + diff.common.count + diff.modified.count == left.count)
            for (leftFile, rightFile) in diff.matches {
                #expect(
                    matched.contains(leftFile) && !rightNames.contains(Trees.spelled(leftFile)),
                    "\(leftFile)")
                #expect(!leftNames.contains(Trees.spelled(rightFile)), "\(rightFile)")
                if Self.namesake(leftFile, rightFile) {
                    try tc.event("paired names the volume takes as one")
                    continue
                }
                #expect(right.contains(rightFile), "\(rightFile)")
                #expect(
                    stringSimilarity(Array(Self.name(leftFile)), Array(Self.name(rightFile)))
                        >= precision)
                if Self.name(leftFile) != leftFile || Self.name(rightFile) != rightFile,
                    leftFile.parentPath != rightFile.parentPath
                {
                    try tc.event("paired across folders")
                }
            }
            #expect(Set(diff.matches.values).count == diff.matches.count)
            #expect(precision < 1 || diff.matches.allSatisfy { Self.namesake($0.key, $0.value) })
            if precision < 1, mode != .none {
                let missed = diff.onlyInLeft.filter { leftFile in
                    diff.onlyInRight.contains {
                        stringSimilarity(Array(Self.name(leftFile)), Array(Self.name($0)))
                            >= precision
                    }
                }
                #expect(missed.isEmpty, "\(missed)")
            }
            switch mode {
                case .all:
                    let rightSides = matched.map(diff.rightPath(for:))
                    #expect(diff.onlyInRight.union(rightSides) == right)
                    #expect(diff.onlyInRight.count + rightSides.count == right.count)
                case .none:
                    #expect(diff.onlyInRight.isEmpty)
                case .leafFoldersOnly:
                    let leaves = Self.leafFolders(left)
                    let inLeaves = right.filter { Self.inLeafFolders($0, leaves) }
                    #expect(
                        diff.onlyInRight
                            == inLeaves.subtracting(left).subtracting(diff.matches.values))
            }
            if !diff.matches.isEmpty { try tc.event("paired") }
        }
    }

    /// A fuzzy pair is the same file when the contents are equal, unless a size tolerance is
    /// set: then it is the same file when the sizes differ by at most that share of the
    /// smaller one. Every other file in both, by the same name or by names the volume takes
    /// as one, is the same file when the contents are equal.
    @Test(.hegel(testCases: 300))
    func fuzzyPairsAreClassifiedByContentOrSize() async throws {
        try await property(
            reaching: ["same size, other content", "sizes apart", "modified pair"]
                + (Trees.caseInsensitive ? ["a namesake under a tolerance"] : [])
        ) { tc in
            let trees = try tc.draw(.oneOf(Self.renamedTrees, Self.fuzzyTrees), named: "trees")
            let precision = try tc.draw(Self.matchPrecision, named: "matchPrecision")
            let tolerance = try tc.draw(
                .oneOf(.element(of: [0.5]), Self.sizeTolerance), named: "sizeTolerance")
            let mode = try tc.draw(Self.mode, named: "mode")
            let leftDirectory = try Trees.write(trees.left, folders: trees.leftFolders)
            let rightDirectory = try Trees.write(trees.right, folders: trees.rightFolders)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            let left = try Trees.read(leftDirectory)

            let diff = try await directoryDifference(
                left: leftDirectory.path(percentEncoded: false),
                right: rightDirectory.path(percentEncoded: false),
                includeOnlyInRight: mode, ignore: Ignore(patterns: []), matchPrecision: precision,
                sizeTolerance: tolerance
            ).get()

            for leftFile in diff.common.union(diff.modified) {
                let leftContent = left[leftFile]!
                let rightContent = try #require(
                    Trees.contents(at: diff.rightPath(for: leftFile), in: rightDirectory))
                let same: Bool
                if let rightFile = diff.matches[leftFile], !Self.namesake(leftFile, rightFile),
                    tolerance > 0
                {
                    let (a, b) = (Double(leftContent.utf8.count), Double(rightContent.utf8.count))
                    same = abs(a - b) <= min(a, b) * tolerance
                    if a == b && leftContent != rightContent {
                        try tc.event("same size, other content")
                    }
                    if a != b { try tc.event("sizes apart") }
                } else {
                    same = leftContent == rightContent
                    if tolerance > 0, let rightFile = diff.matches[leftFile],
                        leftContent.utf8.count == rightContent.utf8.count,
                        Self.namesake(leftFile, rightFile)
                    {
                        try tc.event("a namesake under a tolerance")
                    }
                }
                #expect(diff.common.contains(leftFile) == same, "\(leftFile)")
                if diff.matches[leftFile] != nil && !same { try tc.event("modified pair") }
            }
        }
    }

    /// A renamed file is the same file when its size differs by exactly the share that the
    /// tolerance says, or by less, and it is modified when it differs by one byte more. The
    /// tolerance is a decimal as a user types it, and the check counts in whole numbers.
    @Test(.hegel(testCases: 300))
    func aSizeExactlyAtTheToleranceMeetsIt() async throws {
        try await property(
            examples: [
                // 100 * 0.57 is 56.99999999999999, so a file of 157 bytes was modified
                ["perThousand": 570, "smaller": 100, "beyond": 0, "isLeftSmaller": true]
            ],
            reaching: ["exactly at the tolerance", "just beyond", "an empty file"]
        ) { tc in
            // Many shares of a multiple of 100 are whole numbers, and only those can be exact
            let tens = Gen.int(in: 0...100).map { $0 * 10 }
            let perThousand = try tc.draw(
                .oneOf(.int(in: 0...1000), tens, tens), named: "perThousand")
            let hundreds = Gen.int(in: 0...20).map { $0 * 100 }
            let smaller = try tc.draw(
                .oneOf(.element(of: [0, 1]), .int(in: 0...2000), hundreds, hundreds, hundreds),
                named: "smaller")
            let beyond = try tc.draw(
                .oneOf(.element(of: [0, 1]), .int(in: -1...1), .int(in: -50...50)), named: "beyond")
            let isLeftSmaller = try tc.draw(.bool(), named: "isLeftSmaller")
            let difference = max(0, smaller * perThousand / 1000 + beyond)
            let tolerance = try #require(Double("\(Decimal(perThousand) / 1000)"))
            let sizes = [smaller, smaller + difference]
            let (left, right) = isLeftSmaller ? (sizes[0], sizes[1]) : (sizes[1], sizes[0])
            let leftDirectory = try TestHelpers.createTestDirectory(
                files: ["track01.flac": String(repeating: "a", count: left)])
            let rightDirectory = try TestHelpers.createTestDirectory(
                files: ["track02.flac": String(repeating: "b", count: right)])
            defer {
                try? TestHelpers.cleanupTestDirectory(leftDirectory)
                try? TestHelpers.cleanupTestDirectory(rightDirectory)
            }

            let diff = try await directoryDifference(
                left: leftDirectory.path(percentEncoded: false),
                right: rightDirectory.path(percentEncoded: false),
                ignore: Ignore(patterns: []), matchPrecision: 0.8, sizeTolerance: tolerance
            ).get()

            // Without a tolerance, the contents count
            let isSame =
                perThousand == 0
                ? left == 0 && right == 0 : difference * 1000 <= smaller * perThousand
            #expect(diff.matches == ["track01.flac": "track02.flac"])
            #expect(diff.common == (isSame ? ["track01.flac"] : []))
            #expect(diff.modified == (isSame ? [] : ["track01.flac"]))
            if difference > 0, difference * 1000 == smaller * perThousand {
                try tc.event("exactly at the tolerance")
            }
            if (difference - 1) * 1000 == smaller * perThousand { try tc.event("just beyond") }
            if left == 0 || right == 0 { try tc.event("an empty file") }
        }
    }

    static let paths = Gen.set(
        of: .oneOf(.string(of: .characters("ab/."), count: 1...4), .string(count: 1...12)),
        count: 0...5)

    /// A difference saved as JSON loads back the same: every set and every pair.
    @Test(.hegel(testCases: 500))
    func snapshotsRoundTrip() throws {
        try property { tc in
            let pairs = Gen<[String: String]>.dictionary(
                keys: .string(count: 1...8), values: .string(count: 1...8), count: 0...3)
            let diff = DirectoryDifference(
                onlyInLeft: try tc.draw(Self.paths, named: "onlyInLeft"),
                onlyInRight: try tc.draw(Self.paths, named: "onlyInRight"),
                common: try tc.draw(Self.paths, named: "common"),
                modified: try tc.draw(Self.paths, named: "modified"),
                matches: try tc.draw(pairs, named: "matches"),
                skipped: try tc.draw(Self.paths, named: "skipped"),
                skipReasons: try tc.draw(pairs, named: "skipReasons")
                    .mapValues(SkipReason.recorded),
                newPaths: try tc.draw(pairs, named: "newPaths"))
            let loaded = try JSONDecoder().decode(
                DirectoryDifference.self, from: JSONEncoder().encode(diff))
            #expect(loaded.onlyInLeft == diff.onlyInLeft)
            #expect(loaded.onlyInRight == diff.onlyInRight)
            #expect(loaded.common == diff.common)
            #expect(loaded.modified == diff.modified)
            #expect(loaded.matches == diff.matches)
            #expect(loaded.skipped == diff.skipped)
            // Each skipped item has a reason in the file
            let paths = diff.skipped.union(diff.skipReasons.keys)
            #expect(Set(loaded.skipReasons.keys) == paths)
            #expect(
                paths.allSatisfy {
                    loaded.skipReason(for: $0).description == diff.skipReason(for: $0).description
                })
            #expect(loaded.newPaths == diff.newPaths)
        }
    }

    enum Status: String, Sendable, CaseIterable, CustomStringConvertible {
        case absent, onlyInLeft, onlyInRight, common, modified

        var description: String { rawValue }
    }

    /// Comparing two snapshots puts every file of either into exactly one set: in one snapshot
    /// only, or in both with the same or a changed status. A snapshot compared with itself has
    /// no differences.
    @Test(.hegel(testCases: 200))
    func snapshotComparisonsPartitionTheFiles() async throws {
        let names = ["a", "b", "c", "d", "e"]
        try await property(reaching: ["status changed", "status kept", "in one only"]) { tc in
            let status = Gen.array(
                of: .element(of: Status.allCases), count: names.count...names.count)
            func snapshot(_ statuses: [Status]) -> DirectoryDifference {
                func files(_ status: Status) -> Set<String> {
                    Set(zip(names, statuses).filter { $0.1 == status }.map(\.0))
                }
                return DirectoryDifference(
                    onlyInLeft: files(.onlyInLeft), onlyInRight: files(.onlyInRight),
                    common: files(.common),
                    modified: files(.modified))
            }
            let leftStatus = try tc.draw(status, named: "left")
            let rightStatus = try tc.draw(status, named: "right")
            let (left, right) = (snapshot(leftStatus), snapshot(rightStatus))
            let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(
                left: left, right: right)
            defer {
                try? FileManager.default.removeItem(atPath: leftFile)
                try? FileManager.default.removeItem(atPath: rightFile)
            }

            let diff = try await compareSnapshots(left: leftFile, right: rightFile)
            let itself = try await compareSnapshots(left: leftFile, right: leftFile)

            let both = zip(names, zip(leftStatus, rightStatus)).filter {
                $0.1.0 != .absent && $0.1.1 != .absent
            }
            #expect(
                diff.onlyInLeft
                    == Set(
                        zip(names, zip(leftStatus, rightStatus)).filter {
                            $0.1.0 != .absent && $0.1.1 == .absent
                        }.map(\.0)))
            #expect(
                diff.onlyInRight
                    == Set(
                        zip(names, zip(leftStatus, rightStatus)).filter {
                            $0.1.0 == .absent && $0.1.1 != .absent
                        }.map(\.0)))
            #expect(diff.common == Set(both.filter { $0.1.0 == $0.1.1 }.map(\.0)))
            #expect(diff.modified == Set(both.filter { $0.1.0 != $0.1.1 }.map(\.0)))
            #expect(!itself.hasDifferences)
            #expect(
                itself.common == Set(zip(names, leftStatus).filter { $0.1 != .absent }.map(\.0)))
            if !diff.modified.isEmpty { try tc.event("status changed") }
            if !diff.common.isEmpty { try tc.event("status kept") }
            if !diff.onlyInLeft.isEmpty || !diff.onlyInRight.isEmpty { try tc.event("in one only") }
        }
    }
}
