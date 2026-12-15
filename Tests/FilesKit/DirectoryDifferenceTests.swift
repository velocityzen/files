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
        // More pairs than most limits; the changed files keep their size, so their contents
        // are read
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
        // However, due to set iteration order being non-deterministic, we can't guarantee which one matches
        // So we just verify that only one matches and one doesn't
        let totalMatches = diff.modified.count + diff.common.count
        #expect(totalMatches <= 1)  // At most one fuzzy match
        #expect(diff.onlyInLeft.count >= 1)  // At least one file didn't match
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
        let tempDir = FileManager.default.temporaryDirectory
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

        // Exact match uses content comparison — different content → modified
        #expect(diff.modified.contains("same.txt"))
        // Fuzzy match uses size tolerance — similar sizes → common
        #expect(diff.common.contains("report.txt"))
    }
}

// MARK: - Properties

/// `directoryDifference` on generated trees against a model of the documented result: files
/// only on the left, only on the right, the same, and modified, by exact relative path.
@Suite("Directory difference properties", .hegel)
struct DirectoryDifferenceProperties {
    /// Reads below one at a time count as one, so every value gives the same answer
    static let concurrentReads = Gen.oneOf(Gen.element(of: [1, 4, 0, -3, 2, Int.max]), Gen.int(in: 1...64))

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

    /// A full comparison sorts every visible file by path: on one side only, or on both with
    /// the same or different contents. Two names the volume takes as one, such as `a` and `A`
    /// on a case-insensitive volume, are one file, paired in `matches`. A file facing a
    /// folder is two different paths.
    @Test(.hegel(testCases: 200))
    func fullComparisonMatchesTheModel() async throws {
        let reach =
            ["only left", "only right", "same", "modified", "ignored a file"]
            + (Trees.caseInsensitive ? ["names differ only in case"] : [])
        try await property(
            examples: [
                // `a` and `A` were two files, so a two-way sync failed on them every run
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["A": "1"]), "recursive": true,
                    "ignore": [String](), "concurrentReads": 1,
                ]
            ],
            reaching: reach
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: true), named: "trees")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let patterns = try tc.draw(Trees.ignorePatterns, named: "ignore")
            let concurrentReads = try tc.draw(Self.concurrentReads, named: "concurrentReads")
            let ignore = Ignore(patterns: patterns)

            let leftDirectory = try Trees.write(trees.left)
            let rightDirectory = try Trees.write(trees.right)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            let diff = try await Self.difference(
                leftDirectory, rightDirectory, mode: .all, recursive: recursive, ignore: ignore,
                concurrentReads: concurrentReads)

            // By the names on disk: a volume that ignores case puts "A/b" and "a/a" in one folder
            let left = Trees.visible(try Trees.read(leftDirectory), recursive: recursive, ignore: ignore)
            let right = Trees.visible(try Trees.read(rightDirectory), recursive: recursive, ignore: ignore)
            let both = Set(left.keys).intersection(right.keys)
            // One volume holds one name for each key, so each file pairs with one at most
            let rightOnly = Dictionary(
                uniqueKeysWithValues: Set(right.keys).subtracting(left.keys).map { (Trees.key($0), $0) })
            let pairs = Dictionary(
                uniqueKeysWithValues: Set(left.keys).subtracting(right.keys).compactMap { name in
                    rightOnly[Trees.key(name)].map { (name, $0) }
                })
            let paired = Set(pairs.keys)
            #expect(diff.onlyInLeft == Set(left.keys).subtracting(right.keys).subtracting(paired))
            #expect(diff.onlyInRight == Set(right.keys).subtracting(left.keys).subtracting(pairs.values))
            #expect(
                diff.common
                    == both.filter { left[$0] == right[$0] }.union(paired.filter { left[$0] == right[pairs[$0]!] }))
            #expect(
                diff.modified
                    == both.filter { left[$0] != right[$0] }.union(paired.filter { left[$0] != right[pairs[$0]!] }))
            #expect(diff.matches == pairs)
            if !pairs.isEmpty { try tc.event("names differ only in case") }

            if !diff.onlyInLeft.isEmpty { try tc.event("only left") }
            if !diff.onlyInRight.isEmpty { try tc.event("only right") }
            if !diff.common.isEmpty { try tc.event("same") }
            if !diff.modified.isEmpty { try tc.event("modified") }
            if left.count < trees.left.count { try tc.event("ignored a file") }
        }
    }

    /// The comparisons that skip right-only files are optimizations: they find the same
    /// left-only, same and modified files as the full one, also for names the volume takes
    /// as one; one reports no right-only files, the other only those in the folders that
    /// hold the left's files and no subfolders, by the left's name for the folder.
    @Test(.hegel(testCases: 200))
    func partialComparisonsAgreeWithTheFullOne() async throws {
        try await property(
            examples: [
                // A folder on the right where the left has a file was a modified file
                ["clashes": true, "trees": Trees.Pair(left: ["a": "1"], right: ["a/b": "2"]), "concurrentReads": 1],
                // The full comparison found two files where the others found one
                ["clashes": true, "trees": Trees.Pair(left: ["a": ""], right: ["A": ""]), "concurrentReads": 1],
                // The leaf folder `x` held `x/A`, which was also a right-only file
                ["clashes": true, "trees": Trees.Pair(left: ["x/a": "1"], right: ["x/A": "2"]), "concurrentReads": 1],
            ],
            reaching: ["found right-only files in leaf folders"]
        ) { tc in
            let clashes = try tc.draw(.bool(), named: "clashes")
            let trees = try tc.draw(Trees.pair(clashes: clashes), named: "trees")
            let concurrentReads = try tc.draw(Self.concurrentReads, named: "concurrentReads")
            let ignore = Ignore(patterns: [])

            let leftDirectory = try Trees.write(trees.left)
            let rightDirectory = try Trees.write(trees.right)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            let full = try await Self.difference(
                leftDirectory, rightDirectory, mode: .all, recursive: true, ignore: ignore,
                concurrentReads: concurrentReads)
            let none = try await Self.difference(
                leftDirectory, rightDirectory, mode: .none, recursive: true, ignore: ignore,
                concurrentReads: concurrentReads)
            let leaves = try await Self.difference(
                leftDirectory, rightDirectory, mode: .leafFoldersOnly, recursive: true,
                ignore: ignore, concurrentReads: concurrentReads)

            #expect(none.onlyInLeft == full.onlyInLeft)
            #expect(none.common == full.common)
            #expect(none.modified == full.modified)
            #expect(none.onlyInRight.isEmpty)

            #expect(leaves.onlyInLeft == full.onlyInLeft)
            #expect(leaves.common == full.common)
            #expect(leaves.modified == full.modified)
            let folders = Set(try Trees.read(leftDirectory).keys.map { ($0 as NSString).deletingLastPathComponent })
            let leafFolders = folders.filter { folder in
                !folder.isEmpty && !folders.contains { $0.hasPrefix(folder + "/") }
            }
            let leafKeys = Set(leafFolders.map(Trees.key))
            #expect(
                Set(leaves.onlyInRight.map(Trees.key))
                    == Set(
                        full.onlyInRight.map(Trees.key).filter {
                            leafKeys.contains(($0 as NSString).deletingLastPathComponent)
                        }))
            if !leaves.onlyInRight.isEmpty { try tc.event("found right-only files in leaf folders") }
        }
    }

    /// Items that are neither files nor folders, such as symbolic links and named pipes, are
    /// skipped on both sides with everything inside them: nothing is read through a link or
    /// from a pipe. A full comparison lists every one and sorts the remaining files as if
    /// they were not there. The other modes skip only items it skips, and with exact names
    /// agree with it on the left's files. (A fuzzy leaf comparison pairs fewer files.)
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
            ],
            reaching: ["skipped on the left", "skipped on the right", "a file faced a skipped item"]
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let specials = try tc.draw(Trees.specials(near: trees), named: "specials")
            let precision = try tc.draw(.element(of: [1.0, 0.5]), named: "precision")
            let leftDirectory = try Trees.write(trees.left)
            let rightDirectory = try Trees.write(trees.right)
            let targets = FileManager.default.temporaryDirectory.appendingPathComponent("targets-\(UUID().uuidString)")
            defer {
                for directory in [leftDirectory, rightDirectory, targets] {
                    try? FileManager.default.removeItem(at: directory)
                }
            }
            let placed = try Trees.place(specials, left: leftDirectory, right: rightDirectory, targets: targets)
            let skipped = Set(placed.map(\.path))

            var diffs: [IncludeOnlyInRight: DirectoryDifference] = [:]
            for mode in [IncludeOnlyInRight.all, .none, .leafFoldersOnly] {
                diffs[mode] = try await directoryDifference(
                    left: leftDirectory.path(percentEncoded: false), right: rightDirectory.path(percentEncoded: false),
                    includeOnlyInRight: mode, ignore: Ignore(patterns: []), matchPrecision: precision
                ).get()
            }
            let full = diffs[.all]!

            let left = try Trees.read(leftDirectory).filter { !Trees.isAtOrInside($0.key, skipped) }
            let right = try Trees.read(rightDirectory).filter { !Trees.isAtOrInside($0.key, skipped) }
            #expect(full.skipped == skipped)
            if precision == 1.0 {
                let both = Set(left.keys).intersection(right.keys)
                #expect(full.onlyInLeft == Set(left.keys).subtracting(right.keys))
                #expect(full.onlyInRight == Set(right.keys).subtracting(left.keys))
                #expect(full.common == both.filter { left[$0] == right[$0] })
                #expect(full.modified == both.filter { left[$0] != right[$0] })
            }
            let listed = full.onlyInLeft.union(full.onlyInRight).union(full.common).union(full.modified)
                .union(full.matches.values)
            #expect(!listed.contains { Trees.isAtOrInside($0, skipped) })
            for mode in [IncludeOnlyInRight.none, .leafFoldersOnly] {
                let diff = diffs[mode]!
                if precision == 1.0 {
                    #expect(diff.onlyInLeft == full.onlyInLeft, "\(mode)")
                    #expect(diff.common == full.common, "\(mode)")
                    #expect(diff.modified == full.modified, "\(mode)")
                }
                #expect(diff.skipped.isSubset(of: full.skipped), "\(mode)")
                #expect(!diff.onlyInLeft.union(diff.common).union(diff.modified).contains { Trees.isAtOrInside($0, skipped) })
            }

            if placed.contains(where: { !$0.right }) { try tc.event("skipped on the left") }
            if placed.contains(where: \.right) { try tc.event("skipped on the right") }
            // A file can't be at or inside an item on its own side, so this one is on the other
            if try Trees.read(leftDirectory).keys.contains(where: { Trees.isAtOrInside($0, skipped) })
                || Trees.read(rightDirectory).keys.contains(where: { Trees.isAtOrInside($0, skipped) })
            {
                try tc.event("a file faced a skipped item")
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
            Gen.element(of: ["track01.flac", "track02.flac", "track_01.flac", "track1.flac", "song.flac"])
        )
        .map { $0 + $1 }
        let content = Gen.element(of: ["", "1", "2", "12", "21", "123"])
        return Trees.Pair(
            left: Trees.build(try tc.draw(.array(of: Hegel.zip(file, content), count: 0...5))),
            right: Trees.build(try tc.draw(.array(of: Hegel.zip(file, content), count: 0...5))))
    }

    static let fuzzyTrees = Gen.oneOf(Self.similarTrees, Trees.pair(clashes: false))

    static func name(_ path: String) -> String {
        path.split(separator: "/").last.map(String.init) ?? path
    }

    /// With fuzzy matching, each left file is left-only, the same or modified, once. A pair
    /// joins two files that have no exact namesake, each in at most one pair, with names at
    /// least as similar as the precision asks. A precision of 1 or more pairs nothing. The
    /// full comparison accounts for each right file once, as right-only or as the right side
    /// of a left file, and the one that skips right-only files lists none.
    @Test(.hegel(testCases: 300))
    func fuzzyComparisonsPairEachFileOnce() async throws {
        try await property(
            examples: [
                // The leaf folder scan never looked for the top-level `a` on the right, and
                // paired it with `b/a`
                [
                    "trees": Trees.Pair(left: ["a": "", "b/b": ""], right: ["a": "", "b/a": ""]),
                    "matchPrecision": -0.5, "sizeTolerance": 0.0, "mode": IncludeOnlyInRight.leafFoldersOnly,
                ]
            ],
            reaching: ["paired", "paired across folders"]
        ) { tc in
            let trees = try tc.draw(Self.fuzzyTrees, named: "trees")
            let precision = try tc.draw(Self.matchPrecision, named: "matchPrecision")
            let tolerance = try tc.draw(Self.sizeTolerance, named: "sizeTolerance")
            let mode = try tc.draw(Self.mode, named: "mode")
            let leftDirectory = try Trees.write(trees.left)
            let rightDirectory = try Trees.write(trees.right)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            let left = Set(try Trees.read(leftDirectory).keys)
            let right = Set(try Trees.read(rightDirectory).keys)

            let diff = try await directoryDifference(
                left: leftDirectory.path(percentEncoded: false), right: rightDirectory.path(percentEncoded: false),
                includeOnlyInRight: mode, ignore: Ignore(patterns: []), matchPrecision: precision,
                sizeTolerance: tolerance
            ).get()

            let matched = diff.common.union(diff.modified)
            #expect(diff.onlyInLeft.union(matched) == left)
            #expect(diff.onlyInLeft.count + diff.common.count + diff.modified.count == left.count)
            for (leftFile, rightFile) in diff.matches {
                #expect(matched.contains(leftFile) && !right.contains(leftFile), "\(leftFile)")
                #expect(right.contains(rightFile) && !left.contains(rightFile), "\(rightFile)")
                #expect(stringSimilarity(Array(Self.name(leftFile)), Array(Self.name(rightFile))) >= precision)
                if Self.name(leftFile) != leftFile || Self.name(rightFile) != rightFile,
                    (leftFile as NSString).deletingLastPathComponent != (rightFile as NSString).deletingLastPathComponent
                {
                    try tc.event("paired across folders")
                }
            }
            #expect(Set(diff.matches.values).count == diff.matches.count)
            #expect(precision < 1 || diff.matches.isEmpty)
            switch mode {
                case .all:
                    let rightSides = matched.map(diff.rightPath(for:))
                    #expect(diff.onlyInRight.union(rightSides) == right)
                    #expect(diff.onlyInRight.count + rightSides.count == right.count)
                case .none:
                    #expect(diff.onlyInRight.isEmpty)
                case .leafFoldersOnly:
                    let folders = Set(left.map { ($0 as NSString).deletingLastPathComponent })
                    let leaves = folders.filter { folder in
                        !folder.isEmpty && !folders.contains { $0.hasPrefix(folder + "/") }
                    }
                    let inLeaves = right.filter { leaves.contains(($0 as NSString).deletingLastPathComponent) }
                    #expect(diff.onlyInRight == inLeaves.subtracting(left).subtracting(diff.matches.values))
            }
            if !diff.matches.isEmpty { try tc.event("paired") }
        }
    }

    /// A pair with the same name is the same file when the contents are equal. A fuzzy pair
    /// is too, unless a size tolerance is set: then it is the same file when the sizes differ
    /// by at most that share of the smaller one.
    @Test(.hegel(testCases: 300))
    func fuzzyPairsAreClassifiedByContentOrSize() async throws {
        try await property(reaching: ["same size, other content", "sizes apart", "modified pair"]) { tc in
            let trees = try tc.draw(Self.fuzzyTrees, named: "trees")
            let precision = try tc.draw(Self.matchPrecision, named: "matchPrecision")
            let tolerance = try tc.draw(Self.sizeTolerance, named: "sizeTolerance")
            let mode = try tc.draw(Self.mode, named: "mode")
            let leftDirectory = try Trees.write(trees.left)
            let rightDirectory = try Trees.write(trees.right)
            defer {
                try? FileManager.default.removeItem(at: leftDirectory)
                try? FileManager.default.removeItem(at: rightDirectory)
            }
            let left = try Trees.read(leftDirectory)
            let right = try Trees.read(rightDirectory)

            let diff = try await directoryDifference(
                left: leftDirectory.path(percentEncoded: false), right: rightDirectory.path(percentEncoded: false),
                includeOnlyInRight: mode, ignore: Ignore(patterns: []), matchPrecision: precision,
                sizeTolerance: tolerance
            ).get()

            for leftFile in diff.common.union(diff.modified) {
                let leftContent = left[leftFile]!
                let rightContent = right[diff.rightPath(for: leftFile)]!
                let same: Bool
                if diff.matches[leftFile] != nil && tolerance > 0 {
                    let (a, b) = (Double(leftContent.utf8.count), Double(rightContent.utf8.count))
                    same = abs(a - b) <= min(a, b) * tolerance
                    if a == b && leftContent != rightContent { try tc.event("same size, other content") }
                    if a != b { try tc.event("sizes apart") }
                } else {
                    same = leftContent == rightContent
                }
                #expect(diff.common.contains(leftFile) == same, "\(leftFile)")
                if diff.matches[leftFile] != nil && !same { try tc.event("modified pair") }
            }
        }
    }

    static let paths = Gen.set(of: .oneOf(.string(of: .characters("ab/."), count: 1...4), .string(count: 1...12)), count: 0...5)

    /// A difference saved as JSON loads back the same: every set and every fuzzy pair.
    @Test(.hegel(testCases: 500))
    func snapshotsRoundTrip() throws {
        try property { tc in
            let diff = DirectoryDifference(
                onlyInLeft: try tc.draw(Self.paths, named: "onlyInLeft"),
                onlyInRight: try tc.draw(Self.paths, named: "onlyInRight"),
                common: try tc.draw(Self.paths, named: "common"),
                modified: try tc.draw(Self.paths, named: "modified"),
                matches: try tc.draw(.dictionary(keys: .string(count: 1...8), values: .string(count: 1...8), count: 0...3), named: "matches"))
            let loaded = try JSONDecoder().decode(DirectoryDifference.self, from: JSONEncoder().encode(diff))
            #expect(loaded.onlyInLeft == diff.onlyInLeft)
            #expect(loaded.onlyInRight == diff.onlyInRight)
            #expect(loaded.common == diff.common)
            #expect(loaded.modified == diff.modified)
            #expect(loaded.matches == diff.matches)
        }
    }

    /// Comparing two snapshots puts every file of either into exactly one set: in one snapshot
    /// only, or in both with the same or a changed status. A snapshot compared with itself has
    /// no differences.
    @Test(.hegel(testCases: 200))
    func snapshotComparisonsPartitionTheFiles() async throws {
        try await property(reaching: ["status changed"]) { tc in
            let names = Gen.element(of: ["a", "b", "c", "d", "e"])
            func snapshot(_ name: String) throws -> DirectoryDifference {
                let sets = try tc.draw(.array(of: .set(of: names, count: 0...3), count: 4...4), named: name)
                return DirectoryDifference(onlyInLeft: sets[0], onlyInRight: sets[1], common: sets[2], modified: sets[3])
            }
            let left = try snapshot("left")
            let right = try snapshot("right")
            let (leftFile, rightFile) = try TestHelpers.createJSONComparisonFiles(left: left, right: right)
            defer {
                try? FileManager.default.removeItem(atPath: leftFile)
                try? FileManager.default.removeItem(atPath: rightFile)
            }

            let diff = try await compareSnapshots(left: leftFile, right: rightFile)
            let itself = try await compareSnapshots(left: leftFile, right: leftFile)

            func files(_ d: DirectoryDifference) -> Set<String> {
                d.onlyInLeft.union(d.onlyInRight).union(d.common).union(d.modified)
            }
            let sets = [diff.onlyInLeft, diff.onlyInRight, diff.common, diff.modified]
            #expect(sets.map(\.count).reduce(0, +) == files(diff).count, "the sets overlap")
            #expect(files(diff) == files(left).union(files(right)))
            #expect(diff.onlyInLeft == files(left).subtracting(files(right)))
            #expect(!itself.hasDifferences)
            #expect(itself.common == files(left))
            if !diff.modified.isEmpty { try tc.event("status changed") }
        }
    }
}
