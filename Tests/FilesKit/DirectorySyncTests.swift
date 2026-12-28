import Foundation
import HegelTesting
import Testing

@testable import FilesKit

/// Test suite for directory synchronization functionality
@Suite("DirectorySync")
struct DirectorySyncTests {

    // MARK: - One-Way Sync Tests

    @Test("One-way sync: copy files from left to right")
    func oneWaySyncCopyFiles() async throws {
        let leftFiles = [
            "file1.txt": "content1",
            "file2.txt": "content2",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        // Create isolated ignore patterns (don't load from home directory)
        let ignore = Ignore(patterns: ["*.log", "*.tmp"])

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            ignore: ignore
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 2)
        #expect(results.failed == 0)
        #expect(results.operations.count == 2)
        #expect(results.operations.allSatisfy { $0.type == .copy })

        // Verify files were copied
        let file1 = rightDir.appendingPathComponent("file1.txt")
        let file2 = rightDir.appendingPathComponent("file2.txt")
        #expect(TestHelpers.fileExists(at: file1))
        #expect(TestHelpers.fileExists(at: file2))
        #expect(try TestHelpers.readFile(at: file1) == "content1")
        #expect(try TestHelpers.readFile(at: file2) == "content2")
    }

    @Test("One-way sync: no deletions by default")
    func oneWaySyncNoDeletesByDefault() async throws {
        let leftFiles: [String: String] = [:]
        let rightFiles = [
            "old1.txt": "old content",
            "old2.txt": "old content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should have no operations since deletions are disabled by default
        #expect(results.succeeded == 0)
        #expect(results.failed == 0)
        #expect(results.operations.count == 0)

        // Verify files were NOT deleted
        let file1 = rightDir.appendingPathComponent("old1.txt")
        let file2 = rightDir.appendingPathComponent("old2.txt")
        #expect(TestHelpers.fileExists(at: file1))
        #expect(TestHelpers.fileExists(at: file2))
    }

    @Test("One-way sync: delete files when deletions enabled")
    func oneWaySyncDeleteFilesWhenEnabled() async throws {
        let leftFiles: [String: String] = [:]
        let rightFiles = [
            "old1.txt": "old content",
            "old2.txt": "old content",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            deletions: true, allowEmptySource: true
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 2)
        #expect(results.failed == 0)
        #expect(results.operations.count == 2)
        #expect(results.operations.allSatisfy { $0.type == .delete })

        // Verify files were deleted
        let file1 = rightDir.appendingPathComponent("old1.txt")
        let file2 = rightDir.appendingPathComponent("old2.txt")
        #expect(!TestHelpers.fileExists(at: file1))
        #expect(!TestHelpers.fileExists(at: file2))
    }

    @Test("One-way sync: update modified files")
    func oneWaySyncUpdateFiles() async throws {
        let leftFiles = [
            "file.txt": "new content"
        ]
        let rightFiles = [
            "file.txt": "old content"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 1)
        #expect(results.failed == 0)
        #expect(results.operations.count == 1)
        #expect(results.operations.first?.type == .update)

        // Verify file was updated
        let file = rightDir.appendingPathComponent("file.txt")
        #expect(try TestHelpers.readFile(at: file) == "new content")
    }

    @Test("One-way sync: complete scenario with all operation types")
    func oneWaySyncCompleteScenario() async throws {
        let leftFiles = [
            "common.txt": "same",
            "modified.txt": "left version",
            "left_only.txt": "left",
            "subdir/nested.txt": "nested",
        ]
        let rightFiles = [
            "common.txt": "same",
            "modified.txt": "right version",
            "right_only.txt": "right",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            deletions: true
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 4)  // 2 copies + 1 update + 1 delete
        #expect(results.failed == 0)

        let copyOps = results.operations.filter { $0.type == .copy }
        let updateOps = results.operations.filter { $0.type == .update }
        let deleteOps = results.operations.filter { $0.type == .delete }

        #expect(copyOps.count == 2)
        #expect(updateOps.count == 1)
        #expect(deleteOps.count == 1)

        // Verify final state
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("common.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("left_only.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("subdir/nested.txt")))
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("modified.txt"))
                == "left version")
        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("right_only.txt")))
    }

    // MARK: - Two-Way Sync Tests

    @Test("Two-way sync: copy files from both directories")
    func twoWaySyncCopyBothDirections() async throws {
        let leftFiles = [
            "left_only.txt": "left content"
        ]
        let rightFiles = [
            "right_only.txt": "right content"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .keepNewest)
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 2)
        #expect(results.failed == 0)
        #expect(results.operations.count == 2)
        #expect(results.operations.allSatisfy { $0.type == .copy })

        // Verify files were copied in both directions
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("left_only.txt")))
        #expect(TestHelpers.fileExists(at: leftDir.appendingPathComponent("right_only.txt")))
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("left_only.txt"))
                == "left content")
        #expect(
            try TestHelpers.readFile(at: leftDir.appendingPathComponent("right_only.txt"))
                == "right content")
    }

    @Test("Two-way sync: no deletions in two-way mode")
    func twoWaySyncNoDeleteions() async throws {
        let leftFiles = [
            "left.txt": "left"
        ]
        let rightFiles = [
            "right.txt": "right"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .keepNewest)
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should have no delete operations in two-way sync
        let deleteOps = results.operations.filter { $0.type == .delete }
        #expect(deleteOps.isEmpty)

        // Both files should exist in both directories
        #expect(TestHelpers.fileExists(at: leftDir.appendingPathComponent("left.txt")))
        #expect(TestHelpers.fileExists(at: leftDir.appendingPathComponent("right.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("left.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("right.txt")))
    }

    // MARK: - Conflict Resolution Tests

    @Test("Conflict resolution: keep newest")
    func conflictResolutionKeepNewest() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [:])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let now = Date()
        let older = now.addingTimeInterval(-3600)  // 1 hour ago
        let newer = now

        // Create left file (older)
        try TestHelpers.createFile(
            at: leftDir.appendingPathComponent("file.txt"),
            content: "left content",
            modificationDate: older
        )

        // Create right file (newer)
        try TestHelpers.createFile(
            at: rightDir.appendingPathComponent("file.txt"),
            content: "right content",
            modificationDate: newer
        )

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .keepNewest)
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 1)

        // Both should have the newer content (from right)
        #expect(
            try TestHelpers.readFile(at: leftDir.appendingPathComponent("file.txt"))
                == "right content")
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("file.txt"))
                == "right content")
    }

    @Test("Conflict resolution: keep left")
    func conflictResolutionKeepSource() async throws {
        let leftFiles = [
            "conflict.txt": "left version"
        ]
        let rightFiles = [
            "conflict.txt": "right version"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .keepLeft)
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 1)

        // Both should have left content
        #expect(
            try TestHelpers.readFile(at: leftDir.appendingPathComponent("conflict.txt"))
                == "left version")
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("conflict.txt"))
                == "left version")
    }

    @Test("Conflict resolution: keep right")
    func conflictResolutionKeepDestination() async throws {
        let leftFiles = [
            "conflict.txt": "left version"
        ]
        let rightFiles = [
            "conflict.txt": "right version"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .keepRight)
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 1)

        // Both should have right content
        #expect(
            try TestHelpers.readFile(at: leftDir.appendingPathComponent("conflict.txt"))
                == "right version")
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("conflict.txt"))
                == "right version")
    }

    @Test("Conflict resolution: skip")
    func conflictResolutionSkip() async throws {
        let leftFiles = [
            "conflict.txt": "left version"
        ]
        let rightFiles = [
            "conflict.txt": "right version"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .skip)
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // The sync names the file, but does nothing with it
        #expect(results.failed == 0)
        #expect(results.operations.map(\.type) == [.skip])
        #expect(results.operations.first?.relativePath == "conflict.txt")
        #expect(
            results.operations.first?.reason
                == "different on both sides, and the rule is to keep both files")

        // Both should keep their original content
        #expect(
            try TestHelpers.readFile(at: leftDir.appendingPathComponent("conflict.txt"))
                == "left version")
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("conflict.txt"))
                == "right version")
    }

    @Test("Conflict resolution: multiple conflicts with skip")
    func conflictResolutionMultipleSkip() async throws {
        let leftFiles = [
            "conflict1.txt": "left1",
            "conflict2.txt": "left2",
            "unique.txt": "unique",
        ]
        let rightFiles = [
            "conflict1.txt": "right1",
            "conflict2.txt": "right2",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .skip)
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should only copy the unique file, and list the conflicts
        #expect(
            results.operations.map(\.relativePath)
                == ["conflict1.txt", "conflict2.txt", "unique.txt"])
        #expect(results.operations.map(\.type) == [.skip, .skip, .copy])
    }

    @Test(
        "The command lists the conflicts that it skips", arguments: ["text", "json"],
        [false, true])
    func skippedConflictOutput(format: String, dryRun: Bool) async throws {
        let left = ["a.txt": Data("left".utf8)]
        let right = ["a.txt": Data("right".utf8)]
        try await Sides.with(left: left, right: right) { sides in
            let result = try TestHelpers.runFiles(
                [
                    "sync", sides.leftPath, sides.rightPath, "--two-way",
                    "--conflict-resolution", "skip", "--no-config", "--format", format,
                ] + (dryRun ? ["--dry-run"] : []), in: sides.right)

            #expect(result.status == 0)
            let text = String(decoding: result.stdout, as: UTF8.self)
            #expect(text.contains("a.txt"))
            #expect(text.contains("different on both sides"))
            let after = (
                try TestHelpers.contents(of: sides.left), try TestHelpers.contents(of: sides.right)
            )
            #expect(after == (left, right))
        }
    }

    // MARK: - Dry-Run Tests

    @Test("Dry-run mode: no actual changes made")
    func dryRunNoChanges() async throws {
        let leftFiles = [
            "file1.txt": "content1",
            "file2.txt": "content2",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            dryRun: true
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Operations should be planned and marked as succeeded (but with 0 bytes)
        #expect(results.operations.count == 2)
        #expect(results.succeeded == 2)
        #expect(results.failed == 0)

        // But no actual changes made
        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("file1.txt")))
        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("file2.txt")))
    }

    @Test("Dry-run mode: operations correctly planned")
    func dryRunOperationsPlanned() async throws {
        let leftFiles = [
            "copy.txt": "copy me",
            "update.txt": "new version",
        ]
        let rightFiles = [
            "update.txt": "old version",
            "delete.txt": "delete me",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            deletions: true,
            dryRun: true
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.operations.count == 3)

        let copyOps = results.operations.filter { $0.type == .copy }
        let updateOps = results.operations.filter { $0.type == .update }
        let deleteOps = results.operations.filter { $0.type == .delete }

        #expect(copyOps.count == 1)
        #expect(updateOps.count == 1)
        #expect(deleteOps.count == 1)
    }

    // MARK: - Recursive Tests

    @Test("Recursive sync: syncs nested directories")
    func recursiveSyncNested() async throws {
        let leftFiles = [
            "root.txt": "root",
            "sub1/file1.txt": "sub1",
            "sub1/sub2/deep.txt": "deep",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            recursive: true
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 3)
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("root.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("sub1/file1.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("sub1/sub2/deep.txt")))
    }

    @Test("Non-recursive sync: only syncs root level")
    func nonRecursiveSyncRootOnly() async throws {
        let leftFiles = [
            "root.txt": "root",
            "subdir/nested.txt": "nested",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            recursive: false
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 1)
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("root.txt")))
        #expect(!TestHelpers.fileExists(at: rightDir.appendingPathComponent("subdir/nested.txt")))
    }

    // MARK: - Error Handling Tests

    @Test("Invalid left directory returns error")
    func invalidSourceDirectory() async throws {
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: "/nonexistent/left/12345",
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )

        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should have exactly one result
        #expect(results.count == 1)

        // Should be a failure with initialization operation
        if case .failure(let opError) = results.first {
            #expect(opError.operation.type == .compare)
        } else {
            Issue.record("Expected initialization error")
        }
    }

    @Test("Invalid right directory returns error")
    func invalidDestinationDirectory() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: "/nonexistent/right/12345",
            mode: .oneWay
        )

        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should have exactly one result
        #expect(results.count == 1)

        // Should be a failure with initialization operation
        if case .failure(let opError) = results.first {
            #expect(opError.operation.type == .compare)
        } else {
            Issue.record("Expected initialization error")
        }
    }

    // MARK: - Edge Cases

    @Test("Sync identical directories: no operations needed")
    func syncIdenticalDirectories() async throws {
        let files = [
            "file1.txt": "content1",
            "file2.txt": "content2",
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: files)
        let rightDir = try TestHelpers.createTestDirectory(files: files)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.operations.isEmpty)
        #expect(results.succeeded == 0)
    }

    @Test("Sync empty directories")
    func syncEmptyDirectories() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [:])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.operations.isEmpty)
        #expect(results.succeeded == 0)
    }

    @Test("Sync creates intermediate directories")
    func syncCreatesIntermediateDirectories() async throws {
        let leftFiles = [
            "a/b/c/deep.txt": "deep content"
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 1)
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("a/b/c/deep.txt")))
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("a/b/c/deep.txt"))
                == "deep content")
    }

    @Test("Sync handles empty files")
    func syncHandlesEmptyFiles() async throws {
        let leftFiles = [
            "empty.txt": ""
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        #expect(results.succeeded == 1)
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("empty.txt")))
        #expect(try TestHelpers.readFile(at: rightDir.appendingPathComponent("empty.txt")) == "")
    }

    @Test(".filesignore is not copied during sync")
    func filesignoreNotCopied() async throws {
        let leftFiles = [
            ".filesignore": "*.log\n*.tmp",
            "data.txt": "important data",
            "config.json": "{}",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        // Create isolated ignore patterns (don't load from home directory)
        let ignore = Ignore(patterns: ["*.log", "*.tmp"])

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            ignore: ignore
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should copy 2 files (data.txt and config.json), but NOT .filesignore
        #expect(results.succeeded == 2)
        #expect(results.operations.count == 2)

        // Verify .filesignore was NOT copied
        let filesignorePath = rightDir.appendingPathComponent(".filesignore")
        #expect(!TestHelpers.fileExists(at: filesignorePath))

        // Verify other files were copied
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("data.txt")))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("config.json")))
    }

    @Test(".filesignore stays ignored with a negation pattern")
    func filesignoreCannotBeIncludedExplicitly() async throws {
        let leftFiles = [
            ".filesignore": "*.log\n!.filesignore",
            "data.txt": "important data",
        ]
        let rightFiles: [String: String] = [:]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // A source's !.filesignore could otherwise sync its settings into the destination
        #expect(results.succeeded == 1)
        #expect(results.operations.count == 1)

        let filesignorePath = rightDir.appendingPathComponent(".filesignore")
        #expect(!TestHelpers.fileExists(at: filesignorePath))
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("data.txt")))
    }

    // MARK: - Fuzzy Matching Tests

    @Test("Fuzzy matching: sync files with similar names (one-way)")
    func fuzzyMatchingOneWaySync() async throws {
        let leftFiles = [
            "report.txt": "original report",
            "document.txt": "original document",
        ]
        let rightFiles = [
            "reprot.txt": "typo version",  // typo of report.txt
            "documnet.txt": "typo version",  // typo of document.txt
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let ignore = Ignore(patterns: [])

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            ignore: ignore,
            matchPrecision: 0.8  // Enable fuzzy matching
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should recognize the files as modified (fuzzy matched)
        #expect(results.succeeded == 2)
        #expect(results.failed == 0)
        #expect(results.operations.count == 2)
        #expect(results.operations.allSatisfy { $0.type == .update })

        // With fuzzy matching, files with correct names are created/updated
        let reportFile = rightDir.appendingPathComponent("report.txt")
        let documentFile = rightDir.appendingPathComponent("document.txt")

        #expect(TestHelpers.fileExists(at: reportFile))
        #expect(TestHelpers.fileExists(at: documentFile))

        let reportContent = try String(contentsOf: reportFile, encoding: .utf8)
        let documentContent = try String(contentsOf: documentFile, encoding: .utf8)

        #expect(reportContent == "original report")
        #expect(documentContent == "original document")
    }

    /// A one-way update of a fuzzy pair writes the source's file by the source's name. On a
    /// case-insensitive volume that name can be a destination file a pattern ignores, which
    /// the update once replaced.
    /// One-way sync updates a destination file in the other Unicode form where it is, in
    /// each mode of one-way sync, and leaves no second file. A volume that keeps the forms
    /// apart, as on Linux, once got the source's file next to it in the modes that look each
    /// source file up.
    @Test(
        "One-way sync updates a file in the other Unicode form where it is",
        arguments: [
            (deletions: false, showMoreRight: false), (deletions: false, showMoreRight: true),
            (deletions: true, showMoreRight: false),
        ], DirectoryDifferenceTests.unicodePairs)
    func otherUnicodeFormIsUpdatedWhereItIs(
        options: (deletions: Bool, showMoreRight: Bool), names: [String]
    ) async throws {
        let leftDir = try Trees.write([names[0]: "1"])
        let rightDir = try Trees.write([names[1]: "2"])
        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }
        let before = try Trees.read(rightDir)

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false), mode: .oneWay,
                deletions: options.deletions, showMoreRight: options.showMoreRight,
                ignore: Ignore(patterns: [])))

        #expect(results.failed == 0)
        #expect(results.operations.map(\.type) == [.update])
        let after = try Trees.read(rightDir)
        #expect(Trees.spellings(after.keys) == Trees.spellings(before.keys))
        #expect(Array(after.values) == ["1"])
    }

    @Test("Fuzzy matching: an update by the source's name never replaces an ignored file")
    func fuzzyUpdateKeepsAnIgnoredFile() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: ["report.txt": "new"])
        let rightDir = try TestHelpers.createTestDirectory(files: [
            "REPORT.txt": "kept", "reprot.txt": "old",
        ])
        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                mode: .oneWay, ignore: Ignore(patterns: ["REPORT.txt"]), matchPrecision: 0.8))

        #expect(results.operations.map(\.type) == [.update])
        let right = try Trees.read(rightDir)
        if Trees.caseInsensitive {
            #expect(results.failed == 1)
            #expect(right == ["REPORT.txt": "kept", "reprot.txt": "old"])
        } else {
            #expect(results.failed == 0)
            #expect(right == ["REPORT.txt": "kept", "reprot.txt": "old", "report.txt": "new"])
        }
    }

    @Test("Fuzzy matching: exact match preferred over fuzzy match")
    func fuzzyMatchingPreferExact() async throws {
        let leftFiles = [
            "file.txt": "exact match content"
        ]
        let rightFiles = [
            "file.txt": "old exact",
            "flie.txt": "old typo",  // Similar but not exact
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let ignore = Ignore(patterns: [])

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            ignore: ignore,
            matchPrecision: 0.8
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Should match exact file and leave the typo file alone
        #expect(
            results.operations.contains(where: {
                $0.relativePath == "file.txt" && $0.type == .update
            }))

        // The typo file should still exist and be unchanged
        let typoFile = rightDir.appendingPathComponent("flie.txt")
        #expect(TestHelpers.fileExists(at: typoFile))
        let typoContent = try String(contentsOf: typoFile, encoding: .utf8)
        #expect(typoContent == "old typo")
    }

    @Test("Fuzzy matching: no match when below threshold")
    func fuzzyMatchingBelowThreshold() async throws {
        let leftFiles = [
            "abc.txt": "content abc"
        ]
        let rightFiles = [
            "xyz.txt": "content xyz"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let ignore = Ignore(patterns: [])

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            ignore: ignore,
            matchPrecision: 0.9  // High threshold - these files won't match
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Files should be treated as separate (copy, not update)
        #expect(
            results.operations.contains(where: { $0.relativePath == "abc.txt" && $0.type == .copy })
        )

        // Both files should exist
        let abcFile = rightDir.appendingPathComponent("abc.txt")
        let xyzFile = rightDir.appendingPathComponent("xyz.txt")
        #expect(TestHelpers.fileExists(at: abcFile))
        #expect(TestHelpers.fileExists(at: xyzFile))
    }

    @Test("Fuzzy matching: two-way sync with similar names")
    func fuzzyMatchingTwoWaySync() async throws {
        let leftFiles = [
            "file1.txt": "left content"
        ]
        let rightFiles = [
            "flie1.txt": "right content"  // typo of file1
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let ignore = Ignore(patterns: [])

        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .twoWay(conflictResolution: .keepNewest),
            ignore: ignore,
            matchPrecision: 0.75  // file1.txt and flie1.txt are 0.78 similar
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // The fuzzy pair is resolved between file1.txt and flie1.txt, not a missing file
        #expect(results.failed == 0)
        #expect(results.operations.count == 1)
        #expect(results.operations.first?.type == .update)
    }

    @Test("Fuzzy matching: disabled by default (matchPrecision = 1.0)")
    func fuzzyMatchingDisabledByDefault() async throws {
        let leftFiles = [
            "report.txt": "original"
        ]
        let rightFiles = [
            "reprot.txt": "typo version"
        ]

        let leftDir = try TestHelpers.createTestDirectory(files: leftFiles)
        let rightDir = try TestHelpers.createTestDirectory(files: rightFiles)

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let ignore = Ignore(patterns: [])

        // Default sync without matchPrecision parameter (should be 1.0)
        let stream = await directorySync(
            left: leftDir.path(percentEncoded: false),
            right: rightDir.path(percentEncoded: false),
            mode: .oneWay,
            ignore: ignore
                // matchPrecision not specified, defaults to 1.0
        )
        var results: [OperationResult] = []
        for await opResult in stream {
            results.append(opResult)
        }

        // Files should be treated as separate (copy operation)
        #expect(
            results.operations.contains(where: {
                $0.relativePath == "report.txt" && $0.type == .copy
            }))

        // Both files should exist in right directory
        let reportFile = rightDir.appendingPathComponent("report.txt")
        let typoFile = rightDir.appendingPathComponent("reprot.txt")
        #expect(TestHelpers.fileExists(at: reportFile))
        #expect(TestHelpers.fileExists(at: typoFile))
    }
}

// MARK: - Properties

/// `directorySync` on generated trees against what each mode promises. One-way copies and
/// updates the left's files onto the right, and with deletions makes the right a mirror of
/// the left. Two-way copies each side's own files to the other and resolves files that
/// differ by the chosen strategy, never deleting. A dry run changes nothing and plans what a
/// real run does.
@Suite("Directory sync properties", .hegel)
struct DirectorySyncProperties {
    enum Mode: Sendable, CustomStringConvertible {
        case oneWay(deletions: Bool)
        case twoWay(ConflictResolution)

        var syncMode: SyncMode {
            switch self {
                case .oneWay: .oneWay
                case .twoWay(let resolution): .twoWay(conflictResolution: resolution)
            }
        }

        var deletions: Bool {
            if case .oneWay(let deletions) = self { deletions } else { false }
        }

        /// Which right files the comparison behind this mode looks at
        func rightFiles(showMoreRight: Bool) -> IncludeOnlyInRight {
            switch self {
                case .oneWay(let deletions):
                    deletions ? .all : showMoreRight ? .leafFoldersOnly : .none
                case .twoWay: .all
            }
        }

        var description: String {
            switch self {
                case .oneWay(let deletions): "oneWay(deletions: \(deletions))"
                case .twoWay(let resolution): "twoWay(\(resolution))"
            }
        }
    }

    static let resolutions = [ConflictResolution.keepLeft, .keepRight, .skip, .keepNewest]
    static let mode: Gen<Mode> = .oneOf(
        Gen.bool().map { Mode.oneWay(deletions: $0) },
        Gen.element(of: resolutions).map(Mode.twoWay)
    )
    /// Every mode but the mirror, which gives the right the left's names
    static let keepingMode: Gen<Mode> = .element(
        of: [Mode.oneWay(deletions: false)] + resolutions.map(Mode.twoWay))

    /// One of three times for each file, so newer, older and equally old all occur
    static func modified(_ tree: Trees.Tree) -> Gen<[String: Date]> {
        let paths = tree.keys.sorted()
        return Gen.array(of: Gen.int(in: 0...2), count: paths.count...paths.count).map { times in
            Dictionary(
                uniqueKeysWithValues: zip(
                    paths,
                    times.map { Date(timeIntervalSince1970: 1_600_000_000 + Double($0) * 3_600) }))
        }
    }

    struct Setup: Sendable {
        let left: URL
        let right: URL
        /// The trees as written, by their names on disk
        let leftTree: Trees.Tree
        let rightTree: Trees.Tree
        /// Every folder on each side as written, by its name on disk
        let leftFolders: Set<String>
        let rightFolders: Set<String>
        let leftDates: [String: Date]
        let rightDates: [String: Date]

        func remove() {
            try? FileManager.default.removeItem(at: left)
            try? FileManager.default.removeItem(at: right)
        }

        /// The same directories, seen as holding only the files `isKept` keeps
        func keeping(_ isKept: (String) -> Bool) -> Setup {
            Setup(
                left: left, right: right, leftTree: leftTree.filter { isKept($0.key) },
                rightTree: rightTree.filter { isKept($0.key) }, leftFolders: leftFolders,
                rightFolders: rightFolders, leftDates: leftDates, rightDates: rightDates)
        }
    }

    static func setUp(_ trees: Trees.Pair, _ tc: TestCase) throws -> Setup {
        let leftDates = try tc.draw(Self.modified(trees.left), named: "leftDates")
        let rightDates = try tc.draw(Self.modified(trees.right), named: "rightDates")
        return try write(trees, leftDates: leftDates, rightDates: rightDates)
    }

    static func write(_ trees: Trees.Pair, leftDates: [String: Date], rightDates: [String: Date])
        throws -> Setup
    {
        let left = try Trees.write(trees.left, folders: trees.leftFolders, modified: leftDates)
        let right = try Trees.write(trees.right, folders: trees.rightFolders, modified: rightDates)
        return Setup(
            left: left, right: right, leftTree: try Trees.read(left),
            rightTree: try Trees.read(right),
            leftFolders: try Trees.folders(left), rightFolders: try Trees.folders(right),
            leftDates: leftDates, rightDates: rightDates)
    }

    static func sync(
        _ setup: Setup, _ mode: Mode, recursive: Bool = true, showMoreRight: Bool = false,
        ignore: Ignore, dryRun: Bool = false, matchPrecision: Double = 1.0,
        sizeTolerance: Double = 0.0,
        concurrentReads: Int = defaultConcurrentReads
    ) async -> [OperationResult] {
        await TestHelpers.collect(
            await directorySync(
                left: setup.left.path(percentEncoded: false),
                right: setup.right.path(percentEncoded: false),
                mode: mode.syncMode, recursive: recursive, deletions: mode.deletions,
                allowEmptySource: true,
                showMoreRight: showMoreRight, dryRun: dryRun, ignore: ignore,
                matchPrecision: matchPrecision, sizeTolerance: sizeTolerance,
                concurrentReads: concurrentReads))
    }

    static func failures(_ results: [OperationResult]) -> String {
        "\(results.failedOperations.map { "\($0.operation.relativePath): \($0.error)" })"
    }

    /// The trees each mode should leave, from the visible files of each side
    static func expected(_ setup: Setup, _ mode: Mode, recursive: Bool, ignore: Ignore) -> (
        left: Trees.Tree, right: Trees.Tree
    ) {
        let left = Trees.visible(setup.leftTree, recursive: recursive, ignore: ignore)
        let right = Trees.visible(setup.rightTree, recursive: recursive, ignore: ignore)
        switch mode {
            case .oneWay(let deletions):
                let kept =
                    deletions ? setup.rightTree.filter { right[$0.key] == nil } : setup.rightTree
                return (setup.leftTree, kept.merging(left) { $1 })
            case .twoWay(let resolution):
                var newLeft = setup.leftTree.merging(right) { old, _ in old }
                var newRight = setup.rightTree.merging(left) { old, _ in old }
                for (path, leftContent) in left {
                    guard let rightContent = right[path], rightContent != leftContent else {
                        continue
                    }
                    let leftWins: Bool? =
                        switch resolution {
                            case .keepLeft: true
                            case .keepRight: false
                            case .skip: nil
                            case .keepNewest:
                                setup.leftDates[path] == setup.rightDates[path]
                                    ? nil : setup.leftDates[path]! > setup.rightDates[path]!
                        }
                    if leftWins == true { newRight[path] = leftContent }
                    if leftWins == false { newLeft[path] = rightContent }
                }
                return (newLeft, newRight)
        }
    }

    /// The files that both sides hold with different contents
    static func conflicts(_ setup: Setup, recursive: Bool, ignore: Ignore) -> Set<String> {
        let left = Trees.visible(setup.leftTree, recursive: recursive, ignore: ignore)
        let right = Trees.visible(setup.rightTree, recursive: recursive, ignore: ignore)
        return Set(left.keys.filter { right[$0] != nil && right[$0] != left[$0] })
    }

    /// The conflicts in which both files changed at the same time
    static func simultaneous(_ setup: Setup, recursive: Bool, ignore: Ignore) -> Set<String> {
        conflicts(setup, recursive: recursive, ignore: ignore)
            .filter { setup.leftDates[$0] == setup.rightDates[$0] }
    }

    /// Without names that differ only in case or files facing folders, every mode leaves
    /// exactly the trees it promises and reports no failure.
    @Test(.hegel(testCases: 300))
    func syncLeavesThePromisedTrees() async throws {
        try await property(
            examples: [
                [
                    "trees": Trees.Pair(left: ["a/b": "1"], right: ["a/a": "2"]),
                    "mode": Mode.oneWay(deletions: false),
                    "recursive": true, "showMoreRight": true, "concurrentReads": 1,
                    "ignore": [String](),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ]
            ],
            reaching: ["copied", "updated", "deleted", "skipped a difference"]
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let showMoreRight = try tc.draw(.bool(probability: 0.75), named: "showMoreRight")
            let concurrentReads = try tc.draw(
                DirectoryDifferenceProperties.concurrentReads, named: "concurrentReads")
            let ignore = Ignore(patterns: try tc.draw(Trees.ignorePatterns, named: "ignore"))
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let results = await Self.sync(
                setup, mode, recursive: recursive, showMoreRight: showMoreRight, ignore: ignore,
                concurrentReads: concurrentReads)
            let expected = Self.expected(setup, mode, recursive: recursive, ignore: ignore)

            #expect(results.failed == 0, "\(Self.failures(results))")
            #expect(try Trees.read(setup.left) == expected.left)
            #expect(try Trees.read(setup.right) == expected.right)

            let types = Set(results.operations.map(\.type.description))
            if types.contains("+") { try tc.event("copied") }
            if types.contains("^") { try tc.event("updated") }
            if types.contains("-") { try tc.event("deleted") }
            if case .twoWay = mode, expected.left != expected.right {
                try tc.event("skipped a difference")
            }
        }
    }

    /// After a sync, a second one with the same settings finds nothing to do but what it
    /// can't decide.
    @Test(.hegel(testCases: 200))
    func aSecondSyncFindsNothingToDo() async throws {
        try await property(reaching: ["had work to do"]) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let showMoreRight = try tc.draw(.bool(), named: "showMoreRight")
            let ignore = Ignore(patterns: try tc.draw(Trees.ignorePatterns, named: "ignore"))
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let first = await Self.sync(
                setup, mode, recursive: recursive, showMoreRight: showMoreRight, ignore: ignore)
            let again = await Self.sync(
                setup, mode, recursive: recursive, showMoreRight: showMoreRight, ignore: ignore,
                dryRun: true)

            let work = { (results: [OperationResult]) in
                results.operations.filter { $0.type != .skip && $0.type != .info }.map(
                    \.relativePath)
            }
            #expect(work(again) == [])
            if !work(first).isEmpty { try tc.event("had work to do") }
        }
    }

    /// Sync reports a file as skipped exactly when it doesn't resolve its conflict, and says so
    /// with the reason, on every run. This is each conflict if the rule is to skip them, and one
    /// that changed at the same time on both sides if the newest copy is to win. No other mode
    /// skips a file.
    @Test(.hegel(testCases: 200))
    func syncSkipsOnlyWhatItCannotDecide() async throws {
        try await property(
            examples: [
                // Both changed at the same time, and sync said nothing
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["a": "2"]),
                    "mode": Mode.twoWay(.keepNewest),
                    "recursive": true, "ignore": [String](),
                    "leftDates": ["a": Date(timeIntervalSince1970: 1_600_000_000)],
                    "rightDates": ["a": Date(timeIntervalSince1970: 1_600_000_000)],
                ]
            ],
            reaching: ["changed at the same time", "skipped by the rule"]
        ) { tc in
            let trees = try tc.draw(
                .oneOf(Trees.pair(clashes: false), Trees.conflicts, Trees.conflicts), named: "trees"
            )
            // Only these two modes skip a file
            let mode = try tc.draw(
                .oneOf(
                    .element(of: [Mode.twoWay(.keepNewest), .twoWay(.skip)]), Self.mode),
                named: "mode")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let ignore = Ignore(patterns: try tc.draw(Trees.ignorePatterns, named: "ignore"))
            let leftDates = try tc.draw(Self.modified(trees.left), named: "leftDates")
            // Often the dates of the left, so that both files changed at the same time
            let rightDates = try tc.draw(
                .oneOf(Self.modified(trees.right), .just(leftDates)), named: "rightDates")
            let setup = try Self.write(trees, leftDates: leftDates, rightDates: rightDates)
            defer { setup.remove() }

            let (expected, reason): (Set<String>, String) =
                switch mode {
                    case .twoWay(.keepNewest):
                        (
                            Self.simultaneous(setup, recursive: recursive, ignore: ignore),
                            "changed on both sides at the same time"
                        )
                    case .twoWay(.skip):
                        (
                            Self.conflicts(setup, recursive: recursive, ignore: ignore),
                            "different on both sides, and the rule is to keep both files"
                        )
                    default: ([], "")
                }
            let first = await Self.sync(setup, mode, recursive: recursive, ignore: ignore)
            let again = await Self.sync(
                setup, mode, recursive: recursive, ignore: ignore, dryRun: true)
            for run in [first.operations, again.operations] {
                let skips = run.filter { $0.type == .skip }
                #expect(Set(skips.map(\.relativePath)) == expected)
                #expect(skips.allSatisfy { $0.reason == reason })
            }
            if case .twoWay(.skip) = mode, !expected.isEmpty {
                try tc.event("skipped by the rule")
            } else if !expected.isEmpty {
                try tc.event("changed at the same time")
            }
        }
    }

    /// Showing more of the right, in one-way sync without deletions, lists the right-only
    /// files in the folders that hold the left's files and no subfolders, and plans nothing
    /// for them. No other mode lists any.
    @Test(.hegel(testCases: 200))
    func showingMoreOfTheRightListsItsFiles() async throws {
        try await property(
            examples: [
                [
                    "trees": Trees.Pair(left: ["a/b": "1"], right: ["a/a": "2"]),
                    "mode": Mode.oneWay(deletions: false),
                    "recursive": true, "showMoreRight": true, "ignore": [String](),
                ]
            ],
            reaching: ["showed more of the right"]
        ) { tc in
            let trees = try tc.draw(
                .oneOf(Trees.pair(clashes: false), Trees.rightOnlyFiles, Trees.rightOnlyFiles),
                named: "trees")
            // Only one-way sync without deletions shows more of the right
            let mode = try tc.draw(
                .oneOf(.element(of: [Mode.oneWay(deletions: false)]), Self.mode), named: "mode")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let showMoreRight = try tc.draw(.bool(probability: 0.75), named: "showMoreRight")
            let ignore = Ignore(patterns: try tc.draw(Trees.ignorePatterns, named: "ignore"))
            let setup = try Self.write(trees, leftDates: [:], rightDates: [:])
            defer { setup.remove() }

            let planned = await Self.sync(
                setup, mode, recursive: recursive, showMoreRight: showMoreRight, ignore: ignore,
                dryRun: true)

            var shown = Set<String>()
            if showMoreRight, case .oneWay(deletions: false) = mode {
                let left = Trees.visible(setup.leftTree, recursive: recursive, ignore: ignore)
                let right = Trees.visible(setup.rightTree, recursive: recursive, ignore: ignore)
                let folders = Set(left.keys.map { $0.parentPath })
                let leaves = folders.filter { folder in
                    !folder.isEmpty && !folders.contains { $0.hasPrefix(folder + "/") }
                }
                shown = Set(
                    right.keys.filter {
                        leaves.contains($0.parentPath)
                            && left[$0] == nil
                    })
            }
            #expect(
                Set(planned.operations.filter { $0.type == .info }.map(\.relativePath)) == shown)
            #expect(
                !planned.operations.contains { $0.type != .info && shown.contains($0.relativePath) }
            )
            if !shown.isEmpty { try tc.event("showed more of the right") }
        }
    }

    /// The tree keyed by the name the volume knows each file by. One side can't hold two
    /// names the volume treats as one, so no file is lost.
    static func folded(_ tree: Trees.Tree) -> Trees.Tree {
        Dictionary(uniqueKeysWithValues: tree.map { (Trees.key($0.key), $0.value) })
    }

    static func folded(_ dates: [String: Date]) -> [String: Date] {
        Dictionary(uniqueKeysWithValues: dates.map { (Trees.key($0.key), $0.value) })
    }

    /// Whether a file on one side sits where the other side has a folder that holds files
    static func fileFacesFolder(_ setup: Setup) -> Bool {
        let (left, right) = (folded(setup.leftTree), folded(setup.rightTree))
        return left.keys.contains { name in
            right.keys.contains { $0.hasPrefix(name + "/") || name.hasPrefix($0 + "/") }
        }
    }

    /// Whether a left and a right name differ but are one name to sync: in case only, on a
    /// volume that ignores case, or in Unicode form only
    static func namesDiffer(_ setup: Setup, inCase: Bool) -> Bool {
        setup.leftTree.keys.contains { name in
            setup.rightTree.keys.contains {
                Trees.key($0) == Trees.key(name)
                    && (inCase
                        ? $0 != name
                        : Trees.spelled($0.lowercased()) != Trees.spelled(name.lowercased()))
            }
        }
    }

    static let pairExamples: [Example] = [
        // Both copies replaced the other side's file, so the right's `2` was gone
        [
            "trees": Trees.Pair(left: ["A": "1"], right: ["a": "2"]), "mode": Mode.twoWay(.skip),
            "leftDates": [String: Date](), "rightDates": [String: Date](),
        ],
        // The update replaced the right's folder `a`, and `a/b` in it
        [
            "trees": Trees.Pair(left: ["a": "1"], right: ["a/b": "2"]),
            "mode": Mode.oneWay(deletions: false),
            "leftDates": [String: Date](), "rightDates": [String: Date](),
        ],
        // `a` and `A` were two files, so each copy failed on every run
        [
            "trees": Trees.Pair(left: ["a": "1"], right: ["A": "2"]),
            "mode": Mode.twoWay(.keepLeft),
            "leftDates": [String: Date](), "rightDates": [String: Date](),
        ],
    ]

    /// With files where the other side has a folder, sync can't always finish, but it never
    /// loses what its mode keeps. The left never changes in one-way. One-way without
    /// deletions keeps every right file, as it was or as the left's file at that path. Two-way
    /// keeps every file on both sides, each as it was or as the other side's file at that
    /// path, as the strategy allows. Names that differ only in case on a case-insensitive
    /// volume, or only in Unicode form, are one file.
    @Test(.hegel(testCases: 300))
    func syncNeverLosesWhatItsModeKeeps() async throws {
        try await property(
            examples: Self.pairExamples,
            reaching: ["file facing a folder", "failed"]
                + (Trees.caseInsensitive ? ["names differ only in case"] : [])
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: true), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let results = await Self.sync(setup, mode, ignore: Ignore(patterns: []))
            let left = Self.folded(try Trees.read(setup.left))
            let right = Self.folded(try Trees.read(setup.right))
            let leftBefore = Self.folded(setup.leftTree)
            let rightBefore = Self.folded(setup.rightTree)
            tc.note(
                "after: left \(left.sorted { $0.key < $1.key }), right \(right.sorted { $0.key < $1.key })"
            )
            tc.note("failures: \(Self.failures(results))")

            /// Whether a file is still there, as it was or as the other side's file at its path
            func kept(_ now: String?, _ before: String, _ other: String?) -> Bool {
                now.map { $0 == before || $0 == other } ?? false
            }

            switch mode {
                case .oneWay(let deletions):
                    #expect(left == leftBefore)
                    if deletions {
                        // A mirror keeps none of the right's own files, so it only puts the left's
                        // there
                        for (path, content) in right {
                            #expect(
                                content == rightBefore[path] || content == leftBefore[path],
                                "\(path)")
                        }
                    } else {
                        for (path, content) in rightBefore {
                            #expect(kept(right[path], content, leftBefore[path]), "\(path)")
                        }
                    }

                case .twoWay(let resolution):
                    let leftDates = Self.folded(setup.leftDates)
                    let rightDates = Self.folded(setup.rightDates)
                    for (path, content) in leftBefore {
                        let now = left[path]
                        #expect(kept(now, content, rightBefore[path]), "\(path)")
                        if let now, now != content {
                            #expect(
                                resolution == .keepRight || resolution == .keepNewest, "\(path)")
                            #expect(
                                resolution != .keepNewest || rightDates[path]! > leftDates[path]!,
                                "\(path)")
                        }
                    }
                    for (path, content) in rightBefore {
                        let now = right[path]
                        #expect(kept(now, content, leftBefore[path]), "\(path)")
                        if let now, now != content {
                            #expect(resolution == .keepLeft || resolution == .keepNewest, "\(path)")
                            #expect(
                                resolution != .keepNewest || leftDates[path]! > rightDates[path]!,
                                "\(path)")
                        }
                    }
            }

            if Self.namesDiffer(setup, inCase: true) { try tc.event("names differ only in case") }
            if Self.namesDiffer(setup, inCase: false) {
                try tc.event("names differ only in Unicode form")
            }
            if Self.fileFacesFolder(setup) { try tc.event("file facing a folder") }
            if results.failed > 0 { try tc.event("failed") }
        }
    }

    /// Unless a file sits where the other side has a folder of files, sync finishes in every
    /// mode: it reports no failure. Names that differ only in case on a case-insensitive
    /// volume, or only in Unicode form, are one file, and a folder that holds no file gives
    /// way to a file. Only that and a mirror's deletions remove a folder.
    @Test(.hegel(testCases: 300))
    func syncFinishesUnlessAFileFacesAFolder() async throws {
        try await property(
            examples: Self.pairExamples + [
                // A folder holding only an empty folder stood where the left's file goes
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: [:], rightFolders: ["a/a"]),
                    "mode": Mode.oneWay(deletions: false), "leftDates": [String: Date](),
                    "rightDates": [String: Date](),
                ]
            ],
            reaching: ["an empty folder faced a file"]
                + (Trees.caseInsensitive ? ["names differ only in case"] : [])
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: true), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let results = await Self.sync(setup, mode, ignore: Ignore(patterns: []))

            if !Self.fileFacesFolder(setup) {
                #expect(results.failed == 0, "\(Self.failures(results))")
            }
            // Only a mirror's deletions remove folders. Else a folder goes only where a file
            // took its place, also when the copy failed on a file in it.
            let mirror = if case .oneWay(deletions: true) = mode { true } else { false }
            if !mirror {
                for (folders, directory) in [
                    (setup.leftFolders, setup.left), (setup.rightFolders, setup.right),
                ] {
                    let files = try Trees.read(directory).keys
                    let after = Set(try Trees.folders(directory).map(Trees.key))
                    let replaced = folders.filter { folder in
                        files.contains {
                            Trees.sameOnVolume($0, folder) || Trees.isInside(folder, $0)
                        }
                    }
                    #expect(
                        Set(folders.subtracting(replaced).map(Trees.key)).isSubset(of: after),
                        "\(directory.lastPathComponent)")
                }
            }
            if Self.namesDiffer(setup, inCase: true) { try tc.event("names differ only in case") }
            if trees.rightFolders.contains(where: { Trees.facesFile($0, trees.left.keys) })
                || trees.leftFolders.contains(where: { Trees.facesFile($0, trees.right.keys) })
            {
                try tc.event("an empty folder faced a file")
            }
        }
    }

    /// A sync that reports no failure finished: one-way leaves each of the left's files on the
    /// right, and two-way leaves every file on both sides.
    @Test(.hegel(testCases: 300))
    func aSyncWithoutFailuresIsComplete() async throws {
        try await property(examples: Self.pairExamples, reaching: ["finished", "failed"]) { tc in
            let trees = try tc.draw(Trees.pair(clashes: true), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let results = await Self.sync(setup, mode, ignore: Ignore(patterns: []))
            let left = Self.folded(try Trees.read(setup.left))
            let right = Self.folded(try Trees.read(setup.right))

            if results.failed == 0 {
                switch mode {
                    case .oneWay:
                        #expect(
                            Self.folded(setup.leftTree).allSatisfy { right[$0.key] == $0.value })
                    case .twoWay:
                        let all = Set(Self.folded(setup.leftTree).keys)
                            .union(Self.folded(setup.rightTree).keys)
                        #expect(Set(left.keys) == all)
                        #expect(Set(right.keys) == all)
                }
            }
            try tc.event(results.failed == 0 ? "finished" : "failed")
        }
    }

    /// Sync updates a file under the name it has: in every mode but the mirror, each file
    /// keeps its name on disk, exactly as spelled, also where the other side spells it
    /// another way that names the same file, and each update writes to that name. (A mirror
    /// gives the right the left's names.)
    @Test(.hegel(testCases: 300))
    func syncKeepsTheNamesItFinds() async throws {
        try await property(
            examples: [
                [
                    "trees": Trees.Pair(left: ["\u{E9}": "1"], right: ["e\u{301}": "2"]),
                    "mode": Mode.oneWay(deletions: false), "showMoreRight": false,
                    "leftDates": [String: Date](),
                    "rightDates": [String: Date](),
                ]
            ],
            reaching: (Trees.unicodeForms.isEmpty ? [] : ["names differ only in Unicode form"])
                + (Trees.caseInsensitive ? ["names differ only in case"] : [])
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: true), named: "trees")
            let mode = try tc.draw(Self.keepingMode, named: "mode")
            // One-way sync without deletions compares only the right's leaf folders with it
            let showMoreRight = try tc.draw(.bool(), named: "showMoreRight")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let results = await Self.sync(
                setup, mode, showMoreRight: showMoreRight, ignore: Ignore(patterns: []))

            // Each update writes to the file by the name it has, which a volume that tells the
            // two names apart needs: macOS finds the file by either
            let (leftBase, rightBase) = (
                setup.left.path(percentEncoded: false), setup.right.path(percentEncoded: false)
            )
            for update in results.operations where update.type == .update {
                let onLeft = update.right.hasPrefix(leftBase + "/")
                let name = String(update.right.dropFirst((onLeft ? leftBase : rightBase).count + 1))
                let names = Trees.spellings((onLeft ? setup.leftTree : setup.rightTree).keys)
                #expect(
                    names.contains(Trees.spelled(name)),
                    "\(update.relativePath) -> \(Trees.spelled(name))")
            }
            #expect(
                Trees.spellings(setup.rightTree.keys).isSubset(
                    of: Trees.spellings(try Trees.read(setup.right).keys)))
            if case .twoWay = mode {
                #expect(
                    Trees.spellings(setup.leftTree.keys).isSubset(
                        of: Trees.spellings(try Trees.read(setup.left).keys)))
            }
            if Self.namesDiffer(setup, inCase: true) { try tc.event("names differ only in case") }
            if Self.namesDiffer(setup, inCase: false) {
                try tc.event("names differ only in Unicode form")
            }
        }
    }

    /// Sync leaves items that are neither files nor folders, such as symbolic links and named
    /// pipes, as they are, and everything on the other side at or inside their paths, also
    /// under another spelling of a path that the volume takes as the same name. It syncs the
    /// remaining files as if those were not there, in every mode, and finishes. It reports
    /// each item it meets as skipped: every one when it compares the whole right, in a mirror
    /// and in two-way sync, and otherwise the left's and the right's that a left file faces,
    /// by the left's name for them.
    @Test(.hegel(testCases: 200))
    func specialItemsAreLeftAlone() async throws {
        try await property(
            examples: [
                // A dangling link made the whole sync fail
                [
                    "trees": Trees.Pair(left: ["a": "1", "b": "2"], right: [:]),
                    "mode": Mode.oneWay(deletions: true),
                    "leftDates": [
                        "a": Date(timeIntervalSince1970: 1_600_000_000),
                        "b": Date(timeIntervalSince1970: 1_600_000_000),
                    ],
                    "rightDates": [String: Date](),
                    "specials": [Trees.SpecialItem(right: false, path: "s", kind: .danglingLink)],
                ],
                // The left's `a` faced the right's link `A`, and the copy failed on it
                [
                    "trees": Trees.Pair(left: ["a": ""], right: [:]),
                    "mode": Mode.oneWay(deletions: true),
                    "leftDates": ["a": Date(timeIntervalSince1970: 1_600_000_000)],
                    "rightDates": [String: Date](),
                    "specials": [Trees.SpecialItem(right: true, path: "A", kind: .linkToFile)],
                ],
            ],
            reaching: ["a file faced a skipped item", "skipped a pipe"]
                + (Trees.caseInsensitive ? ["an item faced a file under another spelling"] : [])
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let setup = try Self.setUp(trees, tc)
            let specials = try tc.draw(Trees.specials(near: trees), named: "specials")
            let targets = TestHelpers.temporaryDirectory.appendingPathComponent(
                "targets-\(UUID().uuidString)")
            defer {
                setup.remove()
                try? FileManager.default.removeItem(at: targets)
            }
            let placed = try Trees.place(
                specials, left: setup.left, right: setup.right, targets: targets)
            let paths = Set(placed.map(\.path))
            let before = Trees.describe(placed, left: setup.left, right: setup.right)
            let facing = (
                left: try Trees.read(setup.left).filter { Trees.isAtOrInside($0.key, paths) },
                right: try Trees.read(setup.right).filter { Trees.isAtOrInside($0.key, paths) }
            )
            let rest = setup.keeping { !Trees.isAtOrInside($0, paths) }
            let expected = Self.expected(rest, mode, recursive: true, ignore: Ignore(patterns: []))

            let results = await Self.sync(setup, mode, ignore: Ignore(patterns: []))

            #expect(results.failed == 0, "\(Self.failures(results))")
            #expect(Trees.describe(placed, left: setup.left, right: setup.right) == before)
            #expect(
                try Trees.read(setup.left).filter { Trees.isAtOrInside($0.key, paths) }
                    == facing.left)
            #expect(
                try Trees.read(setup.right).filter { Trees.isAtOrInside($0.key, paths) }
                    == facing.right)
            // A copy lands in the folder an item's placing made, in that folder's case
            let left = try Trees.read(setup.left).filter { !Trees.isAtOrInside($0.key, paths) }
            let right = try Trees.read(setup.right).filter { !Trees.isAtOrInside($0.key, paths) }
            #expect(Trees.byKey(left) == Trees.byKey(expected.left))
            #expect(Trees.byKey(right) == Trees.byKey(expected.right))

            // Two-way sync also skips a conflict it can't resolve
            let reported = Set(
                results.operations.filter {
                    $0.type == .skip && $0.reason?.hasPrefix("not a file or folder") == true
                }
                .map(\.relativePath))
            if case .oneWay(deletions: false) = mode {
                // Without the whole right, sync meets the right's items that a left file faces
                let met = placed.filter { item in
                    !item.right
                        || setup.leftTree.keys.contains { Trees.isAtOrInside($0, [item.path]) }
                }
                #expect(Set(reported.map(Trees.key)) == Set(met.map { Trees.key($0.path) }))
            } else {
                #expect(reported == paths)
            }

            if !facing.left.isEmpty || !facing.right.isEmpty {
                try tc.event("a file faced a skipped item")
            }
            if placed.contains(where: { $0.kind == .pipe }) { try tc.event("skipped a pipe") }
            let files = Array(setup.leftTree.keys) + Array(setup.rightTree.keys)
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

    /// The files in a directory, without the copies under way that sync builds next to them
    static func finished(_ directory: URL) throws -> Trees.Tree {
        // A copy under way can end while the directory is read
        try Trees.read(directory, without: temporaryFileMarker)
    }

    /// Waits until both sides stop changing, and returns them. An operation under way, such
    /// as a delete, can remove a file after its folder is listed and before it is read, so a
    /// read that fails counts as a change.
    static func settled(_ setup: Setup) async throws -> (left: Trees.Tree, right: Trees.Tree) {
        func read() -> (left: Trees.Tree, right: Trees.Tree)? {
            guard let left = try? finished(setup.left), let right = try? finished(setup.right)
            else {
                return nil
            }
            return (left, right)
        }
        var last = read()
        var steady = 0
        for _ in 0..<200 where steady < 5 {
            try await Task.sleep(for: .milliseconds(10))
            let now = read()
            if let now, let last, now.left == last.left, now.right == last.right {
                steady += 1
            } else {
                steady = 0
            }
            last = now
        }
        // Still failing: report why
        return try last ?? (finished(setup.left), finished(setup.right))
    }

    static func cancelled(_ results: [OperationResult]) -> Bool {
        results.contains {
            if case .failure(let failure) = $0 { failure.error is CancellationError } else { false }
        }
    }

    /// A sync whose task is cancelled before it starts its operations changes nothing, in
    /// every mode, and reports the cancellation as its one result. The cancel lands at a
    /// drawn point: while sync compares, while it plans, or once it operates, when it stops
    /// as a reader's cancel stops it.
    @Test(.hegel(testCases: 200))
    func aCancelledSyncChangesNothing() async throws {
        try await property(
            examples: [
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["a": "2"]),
                    "mode": Mode.twoWay(.keepNewest),
                    "yields": 0,
                ]
            ],
            // When a cancel lands depends on timing. A late one is rare in a short run, and
            // `aReaderThatStopsStopsTheSync` cancels after operations start on purpose.
            reaching: ["cancelled before operating"],
            reachingAfter: ["cancelled later": 1_000]
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let yields = try tc.draw(
                .oneOf(.element(of: [0, 1, 2]), .int(in: 0...1000), .int(in: 0...50_000)),
                named: "yields")
            let setup = try Self.write(trees, leftDates: [:], rightDates: [:])
            defer { setup.remove() }
            let plan = await Self.sync(setup, mode, ignore: Ignore(patterns: []), dryRun: true)
                .operations

            let reader = Task { await Self.sync(setup, mode, ignore: Ignore(patterns: [])) }
            for _ in 0..<yields {
                await Task.yield()
            }
            reader.cancel()
            let results = await reader.value
            let after = try await Self.settled(setup)

            if Self.cancelled(results) {
                #expect(results.count == 1 && results.failed == 1)
                #expect(after.left == setup.leftTree)
                #expect(after.right == setup.rightTree)
                try tc.event("cancelled before operating")
            } else {
                // The reader's cancel stops it: the operation under way finishes, and no other
                // starts
                let done = results.operations.count
                #expect(
                    results.operations.map(\.relativePath) == plan.prefix(done).map(\.relativePath))
                let states = [
                    Self.applying(plan.prefix(done), to: setup),
                    Self.applying(plan.prefix(done + 1), to: setup),
                ]
                #expect(
                    states.contains { $0.left == after.left && $0.right == after.right }, "\(after)"
                )
                try tc.event("cancelled later")
            }
        }
    }

    /// The trees after the first `count` of these operations, from the trees before them
    static func applying(_ operations: ArraySlice<FileOperation>, to setup: Setup) -> (
        left: Trees.Tree, right: Trees.Tree
    ) {
        let leftBase = setup.left.path(percentEncoded: false)
        let rightBase = setup.right.path(percentEncoded: false)
        func relative(_ path: String) -> (onLeft: Bool, path: String) {
            path.hasPrefix(leftBase + "/")
                ? (true, String(path.dropFirst(leftBase.count + 1)))
                : (false, String(path.dropFirst(rightBase.count + 1)))
        }
        var trees = (left: setup.leftTree, right: setup.rightTree)
        for operation in operations {
            let destination = relative(operation.right)
            var content: String?
            if operation.type == .copy || operation.type == .update,
                let source = operation.left.map(relative)
            {
                content = source.onLeft ? setup.leftTree[source.path] : setup.rightTree[source.path]
            } else if operation.type != .delete {
                continue
            }
            if destination.onLeft {
                trees.left[destination.path] = content
            } else {
                trees.right[destination.path] = content
            }
        }
        return trees
    }

    /// A reader that is cancelled, or stops reading and drops the stream, stops the sync
    /// before its next operation: the one under way finishes, and no other starts. The stream
    /// buffers results that the reader has not read yet. A cancelled reader still reads
    /// them, so the trees end as the operations it saw left them, or with one more done. A
    /// reader that drops the stream drops them too, so the sync can be further along than
    /// the reader saw: the trees end as a longer part of the plan left them, each operation
    /// whole. `aReaderThatStopsStopsBeforeTheNextOperation` checks that a drop stops it.
    @Test(.hegel(testCases: 200))
    func aReaderThatStopsStopsTheSync() async throws {
        try await property(reaching: [
            "cancelled before the end", "dropped the stream before the end",
        ]) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let cancel = try tc.draw(.bool(), named: "cancel")
            let setup = try Self.write(trees, leftDates: [:], rightDates: [:])
            defer { setup.remove() }
            let plan = await Self.sync(setup, mode, ignore: Ignore(patterns: []), dryRun: true)
                .operations
            // Anywhere in the plan, or past its end
            let stopAfter = try tc.draw(.int(in: 0...(plan.count + 1)), named: "stopAfter")

            @Sendable func read() async -> [OperationResult] {
                var seen: [OperationResult] = []
                let stream = await directorySync(
                    left: setup.left.path(percentEncoded: false),
                    right: setup.right.path(percentEncoded: false),
                    mode: mode.syncMode, deletions: mode.deletions, allowEmptySource: true,
                    ignore: Ignore(patterns: []))
                if stopAfter == 0 {
                    if cancel { withUnsafeCurrentTask { $0?.cancel() } } else { return seen }
                }
                for await result in stream {
                    seen.append(result)
                    if seen.count == stopAfter {
                        if cancel { withUnsafeCurrentTask { $0?.cancel() } } else { break }
                    }
                }
                return seen
            }
            let seen = await Task { await read() }.value
            let after = try await Self.settled(setup)

            let done = seen.operations.count
            #expect(seen.operations.map(\.relativePath) == plan.prefix(done).map(\.relativePath))
            let most = max(done, cancel ? done + 1 : plan.count)
            let states = (done...most).map { Self.applying(plan.prefix($0), to: setup) }
            #expect(
                states.contains { $0.left == after.left && $0.right == after.right }, "\(after)")

            if done + 1 < plan.count {
                try tc.event(
                    cancel ? "cancelled before the end" : "dropped the stream before the end")
            }
        }
    }

    /// A sync whose reader is cancelled, or breaks out of its loop and drops the stream,
    /// finishes the operation under way, so no file is left half copied, and starts no
    /// other: a cancelled one once copied every file. A slow reader can stop when more than one
    /// file is there already, so what counts is how many come after it stopped: at most one.
    @Test(arguments: [true, false])
    func aReaderThatStopsStopsBeforeTheNextOperation(cancel: Bool) async throws {
        let left = try TestHelpers.createTestDirectory(files: [:])
        let right = try TestHelpers.createTestDirectory(files: [:])
        defer {
            try? TestHelpers.cleanupTestDirectory(left)
            try? TestHelpers.cleanupTestDirectory(right)
        }
        // The large file comes first. With cloning off it reports progress while it copies, so
        // the reader can stop during the copy.
        let large = Data(repeating: 7, count: 64 * 1024 * 1024)
        try large.write(to: left.appendingPathComponent("a.bin"))
        for index in 0..<10 {
            try Data("\(index)".utf8).write(to: left.appendingPathComponent("b\(index)"))
        }
        let copies = {
            try FileManager.default.contentsOfDirectory(atPath: right.path(percentEncoded: false))
                .filter { !$0.contains(temporaryFileMarker) }.sorted()
        }

        let reader = Cloning.$isEnabled.withValue(false) {
            Task {
                for await _ in await directorySync(
                    left: left.path(percentEncoded: false),
                    right: right.path(percentEncoded: false),
                    mode: .oneWay,
                    ignore: Ignore(patterns: []))
                {
                    if cancel {
                        withUnsafeCurrentTask { $0?.cancel() }
                    } else {
                        break
                    }
                }
            }
        }
        await reader.value
        let before = try copies()

        // The copy under way finishes on its own time, and a sync that goes on needs some too
        for _ in 0..<500 {
            guard try copies().isEmpty else { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(300))
        let after = try copies()
        #expect(after.count <= before.count + 1, "\(before) became \(after)")
        #expect(after == Array((["a.bin"] + (0..<10).map { "b\($0)" }).prefix(after.count)))
        #expect(try Data(contentsOf: right.appendingPathComponent("a.bin")) == large)
        #expect(try TestHelpers.leftoverTempFiles(in: right).isEmpty)
    }

    /// What a mirror leaves on the right: the left's files, and the folders that hold them,
    /// along with every folder of the right's that its deletions did not empty and no copy
    /// took the place of. The deletions remove the right's files that the left doesn't have
    /// by the same name, spelled the same, and then each folder above them that they leave
    /// empty. A copy goes into a folder the right still has under another spelling of the
    /// same name, and takes the place of one that holds no file.
    static func mirrored(_ setup: Setup) -> (files: Trees.Tree, folders: Set<String>) {
        // A right file named as in the left, also in another Unicode form, stays where it is
        let deleted = setup.rightTree.keys.filter { setup.leftTree[$0] == nil }
        let kept = setup.rightTree.keys.filter { setup.leftTree[$0] != nil }
        var folders = setup.rightFolders
        let depth = { (path: String) in path.split(separator: "/").count }
        for folder in setup.rightFolders.sorted(by: { depth($0) > depth($1) }) {
            let inside = { (path: String) in path.hasPrefix(folder + "/") }
            if deleted.contains(where: inside), !kept.contains(where: inside),
                !folders.contains(where: inside)
            {
                folders.remove(folder)
            }
        }

        var files = Trees.Tree()
        for (path, content) in setup.leftTree.sorted(by: { $0.key < $1.key }) {
            if let name = kept.first(where: { $0 == path }) {
                files[name] = content
                continue
            }
            var landed = ""
            let components = path.split(separator: "/").map(String.init)
            for (index, component) in components.enumerated() {
                let name = landed.isEmpty ? component : landed + "/" + component
                if index == components.count - 1 {
                    // The copy takes the place of a folder that holds no file
                    folders = folders.filter {
                        !Trees.sameOnVolume($0, name) && !Trees.isInside($0, name)
                    }
                    landed = name
                } else if let existing = folders.first(where: { Trees.sameOnVolume($0, name) }) {
                    landed = existing
                } else {
                    folders.insert(name)
                    landed = name
                }
            }
            files[landed] = content
        }
        return (files, folders)
    }

    static let mirrorExamples: [Example] =
        ([
            // A file renamed only in case: the copy replaced `a`, then the deletion of `a` deleted
            // it
            ["trees": Trees.Pair(left: ["A": "1"], right: ["a": "2"])],
            // The mirror left the emptied folder `a/b`, and `a` could not take its place
            ["trees": Trees.Pair(left: ["a": "1"], right: ["a/a": "2", "a/b/a": "2"])],
            // A folder renamed only in case kept its old name, so every mirror copied it again
            ["trees": Trees.Pair(left: ["A/a": "1"], right: ["a/a": "1"])],
            // A fuzzy pair was updated under the left's name, and the right's file was never
            // deleted
            [
                "trees": Trees.Pair(left: ["track01.flac": "1"], right: ["track1.flac": "2"]),
                "matchPrecision": 0.8,
            ],
            // A fuzzy pair within the size tolerance was the same file, so the left's was never
            // copied
            [
                "trees": Trees.Pair(left: ["track01.flac": "1"], right: ["track1.flac": "2"]),
                "matchPrecision": 0.8,
                "sizeTolerance": 0.5,
            ],
            // A name in the other Unicode form was the same file, and kept the right's spelling
            ["trees": Trees.Pair(left: ["\u{E9}": "1"], right: ["e\u{301}": "1"])],
            // A folder holding only an empty folder stood where the left's file goes
            ["trees": Trees.Pair(left: ["a": "1"], right: [:], rightFolders: ["a/a"])],
        ] as [Example]).map { example in
            let defaults: [String: any Sendable] = [
                "matchPrecision": 1.0, "sizeTolerance": 0.0, "leftDates": [String: Date](),
                "rightDates": [String: Date](),
            ]
            return Example(example.values.merging(defaults) { given, _ in given })
        }

    /// A mirror can delete whatever is in its way, so it always finishes, whatever the right
    /// holds and however loosely names are paired: one-way sync with deletions reports no
    /// failure, and leaves the right with the left's files by the left's names, in their case.
    /// A name in another Unicode form is the same name: the file stays where it is, and the
    /// form of a new name is the volume's (Foundation on macOS writes every name
    /// decomposed). It removes
    /// the right's folders that its deletions empty and keeps the others, and a file it
    /// copies takes the place of a folder that holds no file. No ignore pattern is drawn,
    /// because an ignored right file is kept and can stand where a left file goes.
    @Test(.hegel(testCases: 300))
    func mirrorsAlwaysFinish() async throws {
        try await property(
            examples: Self.mirrorExamples,
            reaching: [
                "file facing a folder", "paired by name similarity",
                "a folder of the right's stayed",
            ] + (Trees.unicodeForms.isEmpty ? [] : ["names differ only in Unicode form"])
                + (Trees.caseInsensitive ? ["names differ only in case"] : [])
        ) { tc in
            // Clash trees twice as often, so names that differ only in case or form occur
            let trees = try tc.draw(
                .oneOf(
                    Trees.pair(clashes: true), Trees.pair(clashes: true),
                    DirectoryDifferenceProperties.similarTrees),
                named: "trees")
            let precision = try tc.draw(
                DirectoryDifferenceProperties.matchPrecision, named: "matchPrecision")
            let tolerance = try tc.draw(
                DirectoryDifferenceProperties.sizeTolerance, named: "sizeTolerance")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }
            let expected = Self.mirrored(setup)
            let pairs = try await directoryDifference(
                left: setup.left.path(percentEncoded: false),
                right: setup.right.path(percentEncoded: false),
                ignore: Ignore(patterns: []), matchPrecision: precision, sizeTolerance: tolerance
            ).get().matches

            let results = await Self.sync(
                setup, .oneWay(deletions: true), ignore: Ignore(patterns: []),
                matchPrecision: precision,
                sizeTolerance: tolerance)

            #expect(results.failed == 0, "\(Self.failures(results))")
            let right = try Trees.read(setup.right)
            #expect(right == expected.files)
            #expect(
                Trees.spellings(right.keys.map(Trees.formless))
                    == Trees.spellings(expected.files.keys.map(Trees.formless)))
            #expect(
                Trees.spellings(try Trees.folders(setup.right).map(Trees.formless))
                    == Trees.spellings(expected.folders.map(Trees.formless)))

            if Self.namesDiffer(setup, inCase: true) { try tc.event("names differ only in case") }
            if Self.namesDiffer(setup, inCase: false) {
                try tc.event("names differ only in Unicode form")
            }
            let leftNames = setup.leftTree.keys.map(Trees.key)
            let rightNames = setup.rightTree.keys.map(Trees.key)
            if leftNames.contains(where: { name in
                rightNames.contains { $0.hasPrefix(name + "/") || name.hasPrefix($0 + "/") }
            }) {
                try tc.event("file facing a folder")
            }
            if pairs.contains(where: { Trees.key($0.key) != Trees.key($0.value) }) {
                try tc.event("paired by name similarity")
            }
            if !expected.folders.subtracting(Set(expected.files.keys.flatMap(Trees.ancestors)))
                .isEmpty
            {
                try tc.event("a folder of the right's stayed")
            }
        }
    }

    /// How the inner directory's path is spelled
    enum Spelling: String, Sendable, CaseIterable, CustomStringConvertible {
        case plain, trailingSlash, dotDot, otherCase

        var description: String { rawValue }
    }

    /// Sync refuses two directories when one is inside the other, also through a symbolic
    /// link or under another spelling of the same path, and changes nothing: each side's
    /// files would also be the other's, so a mirror into the folder holding the source would
    /// delete the source. A directory next to the other, whose name only starts with the
    /// other's, is not inside it.
    @Test(.hegel(testCases: 200))
    func nestedDirectoriesAreRefused() async throws {
        let spellings = Spelling.allCases.filter { $0 != .otherCase || Trees.caseInsensitive }
        try await property(
            examples: Trees.caseInsensitive
                ? [
                    // The other case of the outer folder's name hid that the inner one was in it
                    [
                        "outer": Trees.Pair(left: ["a": "1"], right: [:]),
                        "inner": Trees.Pair(left: [:], right: [:]),
                        "mode": Mode.oneWay(deletions: true), "sourceInside": false,
                        "throughLink": false,
                        "folder": "n", "nested": true, "spelling": Spelling.otherCase,
                    ]
                ] : [],
            reaching: ["source inside", "through a link", "next to it", "respelled"]
        ) { tc in
            let outer = try tc.draw(Trees.pair(clashes: false), named: "outer")
            let inner = try tc.draw(Trees.pair(clashes: false), named: "inner")
            let mode = try tc.draw(Self.mode, named: "mode")
            let sourceInside = try tc.draw(.bool(), named: "sourceInside")
            let throughLink = try tc.draw(.bool(), named: "throughLink")
            // `a` can already hold the outer tree's files, unless the outer tree has a file there
            let folder = try tc.draw(
                .element(of: ["n", "n/m"] + (outer.left.keys.contains("a") ? [] : ["a"])),
                named: "folder")
            let nested = try tc.draw(.bool(probability: 0.75), named: "nested")
            let spelling = try tc.draw(.element(of: spellings), named: "spelling")

            let outerDirectory = try Trees.write(outer.left)
            // Not nested: a directory next to the outer one, whose name extends the outer one's
            let innerDirectory =
                nested
                ? outerDirectory.appendingPathComponent(folder)
                : URL(fileURLWithPath: outerDirectory.path(percentEncoded: false) + "n")
                    .appendingPathComponent(folder)
            try FileManager.default.createDirectory(
                at: innerDirectory, withIntermediateDirectories: true)
            // Inner files where the outer tree has a file or a folder are left out
            for (path, content) in inner.left {
                let url = innerDirectory.appendingPathComponent(path)
                guard
                    (try? FileManager.default.createDirectory(
                        at: url.deletingLastPathComponent(), withIntermediateDirectories: true))
                        != nil,
                    !FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
                else {
                    continue
                }
                try Data(content.utf8).write(to: url)
            }
            let link = TestHelpers.temporaryDirectory.appendingPathComponent(
                "link-\(UUID().uuidString)")
            defer {
                try? FileManager.default.removeItem(at: outerDirectory)
                try? FileManager.default.removeItem(
                    atPath: outerDirectory.path(percentEncoded: false) + "n")
                try? FileManager.default.removeItem(at: link)
            }
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: innerDirectory)
            let reached = (throughLink ? link : innerDirectory).path(percentEncoded: false)
            let innerPath =
                switch spelling {
                    case .plain: reached
                    case .trailingSlash: reached + "/"
                    case .dotDot: reached + "/../" + (reached as NSString).lastPathComponent
                    case .otherCase:
                        throughLink
                            ? reached.parentPath + "/"
                                + (reached as NSString).lastPathComponent.uppercased()
                            : (outerDirectory.deletingLastPathComponent().path(
                                percentEncoded: false) as NSString)
                                .appendingPathComponent(
                                    outerDirectory.lastPathComponent.uppercased())
                                + String(
                                    reached.dropFirst(
                                        outerDirectory.path(percentEncoded: false).count))
                }
            let outerPath = outerDirectory.path(percentEncoded: false)
            let before = try Trees.read(outerDirectory)

            let results = await TestHelpers.collect(
                await directorySync(
                    left: sourceInside ? innerPath : outerPath,
                    right: sourceInside ? outerPath : innerPath,
                    mode: mode.syncMode, deletions: mode.deletions, allowEmptySource: true,
                    ignore: Ignore(patterns: [])))

            let refusal = results.compactMap { result -> (String, String)? in
                if case .failure(let failure) = result,
                    case .nestedDirectories(let reportedInner, let reportedOuter) = failure.error
                        as? DirectorySyncError
                {
                    return (reportedInner, reportedOuter)
                }
                return nil
            }
            if nested {
                #expect(results.failed == 1 && results.count == 1)
                #expect(
                    refusal.count == 1 && refusal.first?.0 == innerPath
                        && refusal.first?.1 == outerPath, "\(results)")
                #expect(try Trees.read(outerDirectory) == before)
            } else {
                #expect(refusal.isEmpty, "\(results)")
                try tc.event("next to it")
            }
            if sourceInside { try tc.event("source inside") }
            if throughLink { try tc.event("through a link") }
            if spelling != .plain { try tc.event("respelled") }
        }
    }

    /// A streamed copy of 10 MiB or more reports its progress as successes for the same
    /// operation, the bytes so far rising to the file's size, and still counts as one
    /// operation. A smaller one reports only its result. A clone reports only its result,
    /// whatever its size. Copies and updates, one-way and two-way, report alike: a copy of
    /// exactly 10 MiB once counted twice.
    @Test(.hegel(testCases: 8))
    func largeCopiesCountOnce() async throws {
        let chunk = 10 * 1024 * 1024
        try await property(
            examples: [
                ["sizes": [chunk], "update": [false], "twoWay": false, "cloning": false],
                ["sizes": [2 * chunk], "update": [true], "twoWay": false, "cloning": true],
            ],
            // A short run can miss each of these. The examples have all of them.
            reachingAfter: ["updated": 40, "reported progress": 40].merging(
                TestHelpers.volumeClones ? ["cloned a large file": 40] : [:]
            ) { $1 }
        ) { tc in
            let sizes = try tc.draw(
                .array(
                    of: .element(of: [0, 1, chunk - 1, chunk, 2 * chunk, 2 * chunk + 1]),
                    count: 1...2), named: "sizes")
            // Mostly updates, as a copy of a new file is the simpler case
            let update = try tc.draw(
                .array(of: .bool(probability: 0.75), count: sizes.count...sizes.count),
                named: "update")
            let twoWay = try tc.draw(.bool(), named: "twoWay")
            let cloning = try tc.draw(.bool(), named: "cloning")
            let clones = cloning && TestHelpers.volumeClones
            let left = try TestHelpers.createTestDirectory(files: [:])
            let right = try TestHelpers.createTestDirectory(files: [:])
            defer {
                try? TestHelpers.cleanupTestDirectory(left)
                try? TestHelpers.cleanupTestDirectory(right)
            }
            for (index, size) in sizes.enumerated() {
                try Data(repeating: UInt8(index), count: size).write(
                    to: left.appendingPathComponent("\(index)"))
                // The same size with other bytes, so the file is updated
                if update[index], size > 0 {
                    try Data(repeating: UInt8(index + 100), count: size).write(
                        to: right.appendingPathComponent("\(index)"))
                }
            }

            let results = await Cloning.$isEnabled.withValue(cloning) {
                await TestHelpers.collect(
                    await directorySync(
                        left: left.path(percentEncoded: false),
                        right: right.path(percentEncoded: false),
                        mode: twoWay ? .twoWay(conflictResolution: .keepLeft) : .oneWay,
                        ignore: Ignore(patterns: [])))
            }

            #expect(results.succeeded == sizes.count)
            #expect(results.failed == 0)
            #expect(results.operations.count == sizes.count)
            for (index, size) in sizes.enumerated() {
                let reports = results.compactMap { result -> Int64? in
                    guard case .success(let success) = result,
                        success.operation.relativePath == "\(index)"
                    else {
                        return nil
                    }
                    return success.bytesTransferred
                }
                #expect(reports.last == Int64(size))
                #expect(zip(reports, reports.dropFirst()).allSatisfy { $0 <= $1 })
                #expect((reports.count > 1) == (size >= chunk && !clones), "\(size): \(reports)")
                #expect(
                    try Data(contentsOf: right.appendingPathComponent("\(index)"))
                        == Data(repeating: UInt8(index), count: size))
                if reports.count > 1 { try tc.event("reported progress") }
                if clones, size >= chunk { try tc.event("cloned a large file") }
            }
            if results.operations.contains(where: { $0.type == .update }) {
                try tc.event("updated")
            }
        }
    }

    /// With fuzzy matching, sync acts on each pair the comparison makes. One-way updates a
    /// changed pair under the left's name and leaves the right's file as it is, and a mirror
    /// replaces each pair's right file with the left's file by the left's name. Two-way
    /// resolves each pair between its own two files, so each side keeps its names. Every
    /// file without a partner is copied across under its own name.
    @Test(.hegel(testCases: 300))
    func fuzzySyncFollowsThePairs() async throws {
        try await property(
            examples: [
                // The mirror kept the right's `track02.flac`, paired with the left's `track01.flac`
                [
                    "trees": Trees.Pair(left: ["track01.flac": ""], right: ["track02.flac": ""]),
                    "mode": Mode.oneWay(deletions: true), "showMoreRight": false,
                    "matchPrecision": -0.5,
                    "sizeTolerance": 0.0, "leftDates": [String: Date](),
                    "rightDates": [String: Date](),
                ]
            ],
            reaching: ["resolved a pair", "mirrored a pair"],
            // Needs one-way sync without deletions, more right files shown, a precision that
            // pairs, and a pair with other contents, so a short run can miss it
            reachingAfter: ["updated a pair": 1_000]
        ) { tc in
            // Mostly similar names, which fuzzy matching pairs, and right files renamed from
            // the left's in the same folder, often with other contents
            let trees = try tc.draw(
                .oneOf(
                    DirectoryDifferenceProperties.similarTrees,
                    DirectoryDifferenceProperties.renamedTrees,
                    Trees.pair(clashes: false)),
                named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            // Without it, one-way sync looks each left file up, sees no right file to pair, and
            // updates no pair
            let showMoreRight = try tc.draw(.bool(probability: 0.8), named: "showMoreRight")
            // Mostly a precision that pairs similar names
            let precision = try tc.draw(
                .oneOf(DirectoryDifferenceProperties.matchPrecision, .double(in: 0.5...0.95)),
                named: "matchPrecision")
            let tolerance = try tc.draw(
                DirectoryDifferenceProperties.sizeTolerance, named: "sizeTolerance")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }
            let ignore = Ignore(patterns: [])

            let diff = try await directoryDifference(
                left: setup.left.path(percentEncoded: false),
                right: setup.right.path(percentEncoded: false),
                includeOnlyInRight: mode.rightFiles(showMoreRight: showMoreRight), ignore: ignore,
                matchPrecision: precision, sizeTolerance: tolerance
            ).get()
            let results = await Self.sync(
                setup, mode, showMoreRight: showMoreRight, ignore: ignore,
                matchPrecision: precision,
                sizeTolerance: tolerance)

            var left = setup.leftTree
            var right = setup.rightTree
            switch mode {
                case .oneWay(deletions: false):
                    // A pair of names the volume takes as one is updated by the right's name
                    for path in diff.onlyInLeft.union(diff.modified) {
                        let other =
                            diff.matches[path].map { Trees.key($0) == Trees.key(path) ? $0 : path }
                            ?? path
                        right[other] = setup.leftTree[path]
                    }
                    if diff.modified.contains(where: { diff.matches[$0] != nil }) {
                        try tc.event("updated a pair")
                    }
                case .oneWay(deletions: true):
                    right = setup.leftTree
                    if !diff.matches.isEmpty { try tc.event("mirrored a pair") }
                case .twoWay(let resolution):
                    for path in diff.onlyInLeft { right[path] = setup.leftTree[path] }
                    for path in diff.onlyInRight { left[path] = setup.rightTree[path] }
                    for path in diff.modified {
                        let other = diff.rightPath(for: path)
                        let leftWins: Bool? =
                            switch resolution {
                                case .keepLeft: true
                                case .keepRight: false
                                case .skip: nil
                                case .keepNewest:
                                    setup.leftDates[path] == setup.rightDates[other]
                                        ? nil : setup.leftDates[path]! > setup.rightDates[other]!
                            }
                        if leftWins == true { right[other] = setup.leftTree[path] }
                        if leftWins == false { left[path] = setup.rightTree[other] }
                    }
                    if diff.modified.contains(where: { diff.matches[$0] != nil }) {
                        try tc.event("resolved a pair")
                    }
            }
            #expect(results.failed == 0, "\(Self.failures(results))")
            #expect(try Trees.read(setup.left) == left)
            #expect(try Trees.read(setup.right) == right)
        }
    }

    /// Trees where a left file faces a right folder that holds a file, which no copy may
    /// replace, so most modes plan a failure
    static let facingTrees: Gen<Trees.Pair> = Trees.pair(clashes: true).map { pair in
        var pair = pair
        pair.left["f"] = "1"
        pair.right["f/x"] = "2"
        return pair
    }

    /// A dry run changes nothing on either side, not even a folder, and plans the operations
    /// a real run on the same trees performs, in the order it performs them, failures
    /// included, whatever the settings.
    @Test(.hegel(testCases: 200))
    func dryRunsChangeNothingAndPlanTheRealRun() async throws {
        try await property(
            examples: [
                // A file can't replace a folder that holds a file, so both runs list a failure
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["a/b": "2"]),
                    "mode": Mode.oneWay(deletions: false),
                    "recursive": true, "showMoreRight": false, "ignore": [String](),
                    "matchPrecision": 1.0,
                    "sizeTolerance": 0.0, "leftDates": [String: Date](),
                    "rightDates": [String: Date](),
                ]
            ],
            reaching: ["planned something", "planned a failure"]
        ) { tc in
            let trees = try tc.draw(
                .oneOf(
                    Trees.pair(clashes: true), DirectoryDifferenceProperties.similarTrees,
                    Self.facingTrees), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let showMoreRight = try tc.draw(.bool(), named: "showMoreRight")
            let ignore = Ignore(patterns: try tc.draw(Trees.ignorePatterns, named: "ignore"))
            let precision = try tc.draw(
                DirectoryDifferenceProperties.matchPrecision, named: "matchPrecision")
            let tolerance = try tc.draw(
                DirectoryDifferenceProperties.sizeTolerance, named: "sizeTolerance")
            let dry = try Self.setUp(trees, tc)
            let real = try Self.write(trees, leftDates: dry.leftDates, rightDates: dry.rightDates)
            defer {
                dry.remove()
                real.remove()
            }
            func run(_ setup: Setup, dryRun: Bool) async -> [OperationResult] {
                await Self.sync(
                    setup, mode, recursive: recursive, showMoreRight: showMoreRight, ignore: ignore,
                    dryRun: dryRun,
                    matchPrecision: precision, sizeTolerance: tolerance)
            }

            let planned = await run(dry, dryRun: true)
            let performed = await run(real, dryRun: false)
            #expect(try Trees.folders(dry.left) == dry.leftFolders)
            #expect(try Trees.folders(dry.right) == dry.rightFolders)
            #expect(try Trees.read(dry.left) == dry.leftTree)
            #expect(try Trees.read(dry.right) == dry.rightTree)

            func summary(_ results: [OperationResult], _ setup: Setup) -> [String] {
                let leftBase = setup.left.path(percentEncoded: false)
                return results.operations.map { operation in
                    let direction =
                        operation.left.map { $0.hasPrefix(leftBase) ? "->" : "<-" } ?? "x"
                    return "\(operation.type) \(direction) \(operation.relativePath)"
                }
            }
            #expect(summary(planned, dry) == summary(performed, real))
            if !planned.isEmpty { try tc.event("planned something") }
            if performed.failed > 0 { try tc.event("planned a failure") }
        }
    }
}
