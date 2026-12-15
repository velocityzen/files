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
            deletions: true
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

        // Should have no operations for the conflicting file
        #expect(results.operations.isEmpty)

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

        // Should only copy the unique file
        #expect(results.operations.count == 1)
        #expect(results.operations.first?.relativePath == "unique.txt")
        #expect(results.operations.first?.type == .copy)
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

        var description: String {
            switch self {
                case .oneWay(let deletions): "oneWay(deletions: \(deletions))"
                case .twoWay(let resolution): "twoWay(\(resolution))"
            }
        }
    }

    static let mode: Gen<Mode> = .oneOf(
        Gen.bool().map { Mode.oneWay(deletions: $0) },
        Gen.element(of: [ConflictResolution.keepLeft, .keepRight, .skip, .keepNewest]).map(Mode.twoWay)
    )

    /// One of three times for each file, so newer, older and equally old all occur
    static func modified(_ tree: Trees.Tree) -> Gen<[String: Date]> {
        let paths = tree.keys.sorted()
        return Gen.array(of: Gen.int(in: 0...2), count: paths.count...paths.count).map { times in
            Dictionary(uniqueKeysWithValues: zip(paths, times.map { Date(timeIntervalSince1970: 1_600_000_000 + Double($0) * 3_600) }))
        }
    }

    struct Setup {
        let left: URL
        let right: URL
        /// The trees as written, by their names on disk
        let leftTree: Trees.Tree
        let rightTree: Trees.Tree
        let leftDates: [String: Date]
        let rightDates: [String: Date]

        func remove() {
            try? FileManager.default.removeItem(at: left)
            try? FileManager.default.removeItem(at: right)
        }
    }

    static func setUp(_ trees: Trees.Pair, _ tc: TestCase) throws -> Setup {
        let leftDates = try tc.draw(Self.modified(trees.left), named: "leftDates")
        let rightDates = try tc.draw(Self.modified(trees.right), named: "rightDates")
        return try write(trees, leftDates: leftDates, rightDates: rightDates)
    }

    static func write(_ trees: Trees.Pair, leftDates: [String: Date], rightDates: [String: Date]) throws -> Setup {
        let left = try Trees.write(trees.left, modified: leftDates)
        let right = try Trees.write(trees.right, modified: rightDates)
        return Setup(
            left: left, right: right, leftTree: try Trees.read(left), rightTree: try Trees.read(right),
            leftDates: leftDates, rightDates: rightDates)
    }

    static func sync(
        _ setup: Setup, _ mode: Mode, recursive: Bool = true, showMoreRight: Bool = false,
        ignore: Ignore, dryRun: Bool = false, concurrentReads: Int = defaultConcurrentReads
    ) async -> [OperationResult] {
        await TestHelpers.collect(
            await directorySync(
                left: setup.left.path(percentEncoded: false),
                right: setup.right.path(percentEncoded: false),
                mode: mode.syncMode, recursive: recursive, deletions: mode.deletions,
                showMoreRight: showMoreRight, dryRun: dryRun, ignore: ignore,
                concurrentReads: concurrentReads))
    }

    /// The trees each mode should leave, from the visible files of each side
    static func expected(_ setup: Setup, _ mode: Mode, recursive: Bool, ignore: Ignore) -> (left: Trees.Tree, right: Trees.Tree) {
        let left = Trees.visible(setup.leftTree, recursive: recursive, ignore: ignore)
        let right = Trees.visible(setup.rightTree, recursive: recursive, ignore: ignore)
        switch mode {
            case .oneWay(let deletions):
                let kept = deletions ? setup.rightTree.filter { right[$0.key] == nil } : setup.rightTree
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

    /// Without names that differ only in case or files facing folders, every mode leaves
    /// exactly the trees it promises, reports no failures, and a second run finds nothing
    /// to do. When the newest copy wins and both copies changed at the same time, sync
    /// can't choose: it reports the file as skipped, on every run.
    @Test(.hegel(testCases: 300))
    func syncLeavesThePromisedTrees() async throws {
        try await property(
            examples: [
                [
                    "trees": Trees.Pair(left: ["a/b": "1"], right: ["a/a": "2"]), "mode": Mode.oneWay(deletions: false),
                    "recursive": true, "showMoreRight": true, "concurrentReads": 1, "ignore": [String](),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ],
                // Both changed at the same time, and sync said nothing
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["a": "2"]), "mode": Mode.twoWay(.keepNewest),
                    "recursive": true, "showMoreRight": false, "concurrentReads": 1, "ignore": [String](),
                    "leftDates": ["a": Date(timeIntervalSince1970: 1_600_000_000)],
                    "rightDates": ["a": Date(timeIntervalSince1970: 1_600_000_000)],
                ],
            ],
            reaching: [
                "copied", "updated", "deleted", "skipped a difference", "showed more of the right",
                "changed at the same time",
            ]
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let recursive = try tc.draw(.bool(probability: 0.8), named: "recursive")
            let showMoreRight = try tc.draw(.bool(probability: 0.75), named: "showMoreRight")
            let concurrentReads = try tc.draw(DirectoryDifferenceProperties.concurrentReads, named: "concurrentReads")
            let ignore = Ignore(patterns: try tc.draw(Trees.ignorePatterns, named: "ignore"))
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let results = await Self.sync(
                setup, mode, recursive: recursive, showMoreRight: showMoreRight, ignore: ignore,
                concurrentReads: concurrentReads)
            let expected = Self.expected(setup, mode, recursive: recursive, ignore: ignore)

            #expect(results.failed == 0, "\(results.failedOperations.map { "\($0.operation.relativePath): \($0.error)" })")
            #expect(try Trees.read(setup.left) == expected.left)
            #expect(try Trees.read(setup.right) == expected.right)
            let again = await Self.sync(setup, mode, recursive: recursive, ignore: ignore, dryRun: true)
            #expect(again.operations.filter { $0.type != .skip }.map(\.relativePath) == [])

            // Equal times were once skipped without a word
            var simultaneous = Set<String>()
            if case .twoWay(.keepNewest) = mode {
                let left = Trees.visible(setup.leftTree, recursive: recursive, ignore: ignore)
                let right = Trees.visible(setup.rightTree, recursive: recursive, ignore: ignore)
                simultaneous = Set(
                    left.keys.filter {
                        right[$0] != nil && right[$0] != left[$0] && setup.leftDates[$0] == setup.rightDates[$0]
                    })
            }
            for run in [results.operations, again.operations] {
                let skips = run.filter { $0.type == .skip }
                #expect(Set(skips.map(\.relativePath)) == simultaneous)
                #expect(skips.allSatisfy { $0.reason == "changed on both sides at the same time" })
            }
            if !simultaneous.isEmpty { try tc.event("changed at the same time") }

            // Showing more of the right lists, and changes nothing for, the right-only files
            // in the folders that hold the left's files and no subfolders
            var shown = Set<String>()
            if showMoreRight, case .oneWay(deletions: false) = mode {
                let left = Trees.visible(setup.leftTree, recursive: recursive, ignore: ignore)
                let right = Trees.visible(setup.rightTree, recursive: recursive, ignore: ignore)
                let folders = Set(left.keys.map { ($0 as NSString).deletingLastPathComponent })
                let leaves = folders.filter { folder in
                    !folder.isEmpty && !folders.contains { $0.hasPrefix(folder + "/") }
                }
                shown = Set(right.keys.filter { leaves.contains(($0 as NSString).deletingLastPathComponent) && left[$0] == nil })
            }
            #expect(Set(results.operations.filter { $0.type == .info }.map(\.relativePath)) == shown)
            if !shown.isEmpty { try tc.event("showed more of the right") }

            let types = Set(results.operations.map(\.type.description))
            if types.contains("+") { try tc.event("copied") }
            if types.contains("^") { try tc.event("updated") }
            if types.contains("-") { try tc.event("deleted") }
            if case .twoWay = mode, expected.left != expected.right { try tc.event("skipped a difference") }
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

    /// With files where the other side has a folder, sync can't always finish, but it never
    /// loses what its mode keeps, and with none it finishes: names that differ only in case
    /// on a case-insensitive volume are one file. The left never
    /// changes in one-way. One-way without deletions keeps every right file, as it was or
    /// as the left's file at that path. Two-way keeps every file on both sides, each as it
    /// was or as the other side's file at that path, as the strategy allows. When sync
    /// reports no failure it finished: one-way left the left's files on the right, and
    /// two-way left every file on both sides.
    @Test(.hegel(testCases: 300))
    func syncNeverLosesWhatItsModeKeeps() async throws {
        let reach =
            ["file facing a folder", "failed", "finished"]
            + (Trees.caseInsensitive ? ["names differ only in case"] : [])
        try await property(
            examples: [
                // Both copies replaced the other side's file, so the right's `2` was gone
                [
                    "trees": Trees.Pair(left: ["A": "1"], right: ["a": "2"]), "mode": Mode.twoWay(.skip),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ],
                // The update replaced the right's folder `a`, and `a/b` in it
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["a/b": "2"]), "mode": Mode.oneWay(deletions: false),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ],
                // `a` and `A` were two files, so each copy failed on every run
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["A": "2"]), "mode": Mode.twoWay(.keepLeft),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ],
            ],
            reaching: reach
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
            tc.note("after: left \(left.sorted { $0.key < $1.key }), right \(right.sorted { $0.key < $1.key })")
            tc.note("failures: \(results.failedOperations.map { "\($0.operation.relativePath): \($0.error)" })")

            switch mode {
                case .oneWay(let deletions):
                    #expect(left == leftBefore)
                    if deletions {
                        for (path, content) in right {
                            #expect(content == rightBefore[path] || content == leftBefore[path], "\(path)")
                        }
                    } else {
                        for (path, content) in rightBefore {
                            #expect(right[path] == content || right[path] == leftBefore[path], "\(path)")
                        }
                    }
                    if results.failed == 0 {
                        #expect(leftBefore.allSatisfy { right[$0.key] == $0.value })
                    }


                case .twoWay(let resolution):
                    let leftDates = Self.folded(setup.leftDates)
                    let rightDates = Self.folded(setup.rightDates)
                    for (path, content) in leftBefore {
                        let now = left[path]
                        #expect(now == content || now == rightBefore[path], "\(path)")
                        if now != content {
                            #expect(resolution == .keepRight || resolution == .keepNewest, "\(path)")
                            #expect(resolution != .keepNewest || rightDates[path]! > leftDates[path]!, "\(path)")
                        }
                    }
                    for (path, content) in rightBefore {
                        let now = right[path]
                        #expect(now == content || now == leftBefore[path], "\(path)")
                        if now != content {
                            #expect(resolution == .keepLeft || resolution == .keepNewest, "\(path)")
                            #expect(resolution != .keepNewest || leftDates[path]! > rightDates[path]!, "\(path)")
                        }
                    }
                    if results.failed == 0 {
                        #expect(Set(left.keys) == Set(right.keys))
                    }
            }

            let leftNames = Set(setup.leftTree.keys)
            let rightNames = Set(setup.rightTree.keys)
            if leftNames.contains(where: { name in rightNames.contains { $0 != name && Trees.key($0) == Trees.key(name) } }) {
                try tc.event("names differ only in case")
            }
            let fileFacesFolder = leftBefore.keys.contains { name in
                rightBefore.keys.contains { $0.hasPrefix(name + "/") || name.hasPrefix($0 + "/") }
            }
            if fileFacesFolder {
                try tc.event("file facing a folder")
            } else {
                #expect(results.failed == 0, "\(results.failedOperations.map { "\($0.operation.relativePath): \($0.error)" })")
            }
            try tc.event(results.failed == 0 ? "finished" : "failed")
        }
    }

    /// Sync leaves items that are neither files nor folders, such as symbolic links and named
    /// pipes, as they are, and everything on the other side at or inside their paths, in
    /// every mode; it reports each one it meets as skipped, and finishes. Every one is met
    /// when the whole right is compared: in a mirror and in two-way sync.
    @Test(.hegel(testCases: 200))
    func specialItemsAreLeftAlone() async throws {
        try await property(
            examples: [
                // A dangling link made the whole sync fail
                [
                    "trees": Trees.Pair(left: ["a": "1", "b": "2"], right: [:]), "mode": Mode.oneWay(deletions: true),
                    "specials": [Trees.SpecialItem(right: false, path: "s", kind: .danglingLink)],
                ]
            ],
            reaching: ["a file faced a skipped item", "skipped a pipe"]
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let specials = try tc.draw(Trees.specials(near: trees), named: "specials")
            let setup = try Self.write(trees, leftDates: [:], rightDates: [:])
            let targets = FileManager.default.temporaryDirectory.appendingPathComponent("targets-\(UUID().uuidString)")
            defer {
                setup.remove()
                try? FileManager.default.removeItem(at: targets)
            }
            let placed = try Trees.place(specials, left: setup.left, right: setup.right, targets: targets)
            let paths = Set(placed.map(\.path))
            let before = Trees.describe(placed, left: setup.left, right: setup.right)
            let facing = (
                left: try Trees.read(setup.left).filter { Trees.isAtOrInside($0.key, paths) },
                right: try Trees.read(setup.right).filter { Trees.isAtOrInside($0.key, paths) })

            let results = await Self.sync(setup, mode, ignore: Ignore(patterns: []))

            #expect(results.failed == 0, "\(results.failedOperations.map { "\($0.operation.relativePath): \($0.error)" })")
            #expect(Trees.describe(placed, left: setup.left, right: setup.right) == before)
            #expect(try Trees.read(setup.left).filter { Trees.isAtOrInside($0.key, paths) } == facing.left)
            #expect(try Trees.read(setup.right).filter { Trees.isAtOrInside($0.key, paths) } == facing.right)
            let reported = Set(results.operations.filter { $0.type == .skip }.map(\.relativePath))
            #expect(reported.isSubset(of: paths))
            #expect(Set(placed.filter { !$0.right }.map(\.path)).isSubset(of: reported))
            if case .oneWay(deletions: false) = mode {} else {
                #expect(reported == paths)
            }

            if !facing.left.isEmpty || !facing.right.isEmpty { try tc.event("a file faced a skipped item") }
            if placed.contains(where: { $0.kind == .pipe }) { try tc.event("skipped a pipe") }
        }
    }

    /// A sync whose task is cancelled while it compares changes nothing, in every mode, and
    /// reports the cancellation as its one result.
    @Test(.hegel(testCases: 100))
    func aCancelledSyncChangesNothing() async throws {
        try await property { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let setup = try Self.write(trees, leftDates: [:], rightDates: [:])
            defer { setup.remove() }

            let reader = Task {
                withUnsafeCurrentTask { $0?.cancel() }
                return await Self.sync(setup, mode, ignore: Ignore(patterns: []))
            }
            let results = await reader.value

            #expect(results.count == 1 && results.failed == 1)
            if case .failure(let failure) = results.first {
                #expect(failure.error is CancellationError)
            }
            #expect(try Trees.read(setup.left) == setup.leftTree)
            #expect(try Trees.read(setup.right) == setup.rightTree)
        }
    }

    /// A sync whose reader is cancelled finishes the operation under way, so no file is left
    /// half copied, and starts no other: it once copied every file.
    @Test
    func cancellingTheReaderStopsBeforeTheNextOperation() async throws {
        let left = try TestHelpers.createTestDirectory(files: [:])
        let right = try TestHelpers.createTestDirectory(files: [:])
        defer {
            try? TestHelpers.cleanupTestDirectory(left)
            try? TestHelpers.cleanupTestDirectory(right)
        }
        // The large file comes first and reports progress while it copies
        let large = Data(repeating: 7, count: 64 * 1024 * 1024)
        try large.write(to: left.appendingPathComponent("a.bin"))
        for index in 0..<10 {
            try Data("\(index)".utf8).write(to: left.appendingPathComponent("b\(index)"))
        }

        let reader = Task {
            for await _ in await directorySync(
                left: left.path(percentEncoded: false), right: right.path(percentEncoded: false), mode: .oneWay,
                ignore: Ignore(patterns: []))
            {
                withUnsafeCurrentTask { $0?.cancel() }
            }
        }
        await reader.value

        // The copy under way finishes on its own time
        let copied = right.appendingPathComponent("a.bin")
        for _ in 0..<500 where (try? Data(contentsOf: copied))?.count != large.count {
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .milliseconds(300))
        let names = try FileManager.default.contentsOfDirectory(atPath: right.path(percentEncoded: false))
        #expect(names == ["a.bin"])
        #expect(try Data(contentsOf: copied) == large)
    }

    /// A mirror can delete whatever is in its way, so it always finishes, whatever the right
    /// holds: one-way sync with deletions reports no failure, and leaves the right with the
    /// left's files by the left's names and no folder the left does not have. No ignore
    /// pattern is drawn, because an ignored right file is kept and can stand where a left
    /// file goes.
    @Test(.hegel(testCases: 300))
    func mirrorsAlwaysFinish() async throws {
        try await property(
            examples: [
                // A file renamed only in case: the copy replaced `a`, then the deletion of `a` deleted it
                [
                    "trees": Trees.Pair(left: ["A": "1"], right: ["a": "2"]),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ],
                // The mirror left the emptied folder `a/b`, and `a` could not take its place
                [
                    "trees": Trees.Pair(left: ["a": "1"], right: ["a/a": "2", "a/b/a": "2"]),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ],
                // A folder renamed only in case kept its old name, so every mirror copied it again
                [
                    "trees": Trees.Pair(left: ["A/a": "1"], right: ["a/a": "1"]),
                    "leftDates": [String: Date](), "rightDates": [String: Date](),
                ],
            ],
            reaching: ["file facing a folder"] + (Trees.caseInsensitive ? ["names differ only in case"] : [])
        ) { tc in
            let trees = try tc.draw(Trees.pair(clashes: true), named: "trees")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }

            let results = await Self.sync(setup, .oneWay(deletions: true), ignore: Ignore(patterns: []))

            #expect(results.failed == 0, "\(results.failedOperations.map { "\($0.operation.relativePath): \($0.error)" })")
            #expect(try Trees.read(setup.right) == setup.leftTree)
            #expect(try Trees.folders(setup.right) == Trees.folders(setup.left))

            let leftNames = Set(setup.leftTree.keys)
            let rightNames = Set(setup.rightTree.keys)
            if leftNames.contains(where: { name in rightNames.contains { $0 != name && Trees.key($0) == Trees.key(name) } }) {
                try tc.event("names differ only in case")
            }
            if leftNames.contains(where: { name in
                rightNames.contains { Trees.key($0).hasPrefix(Trees.key(name) + "/") || Trees.key(name).hasPrefix(Trees.key($0) + "/") }
            }) {
                try tc.event("file facing a folder")
            }
        }
    }

    /// Sync refuses two directories when one is inside the other, also through a symbolic
    /// link, and changes nothing: each side's files would also be the other's, so a mirror
    /// into the folder holding the source would delete the source.
    @Test(.hegel(testCases: 200))
    func nestedDirectoriesAreRefused() async throws {
        try await property(reaching: ["source inside", "through a link"]) { tc in
            let outer = try tc.draw(Trees.pair(clashes: false), named: "outer")
            let inner = try tc.draw(Trees.pair(clashes: false), named: "inner")
            let mode = try tc.draw(Self.mode, named: "mode")
            let sourceInside = try tc.draw(.bool(), named: "sourceInside")
            let throughLink = try tc.draw(.bool(), named: "throughLink")
            // `a` can already hold the outer tree's files, unless the outer tree has a file there
            let folder = try tc.draw(
                .element(of: ["n", "n/m"] + (outer.left.keys.contains("a") ? [] : ["a"])), named: "folder")

            let outerDirectory = try Trees.write(outer.left)
            let innerDirectory = outerDirectory.appendingPathComponent(folder)
            try FileManager.default.createDirectory(at: innerDirectory, withIntermediateDirectories: true)
            // Inner files where the outer tree has a file or a folder are left out
            for (path, content) in inner.left {
                let url = innerDirectory.appendingPathComponent(path)
                guard (try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)) != nil,
                    !FileManager.default.fileExists(atPath: url.path(percentEncoded: false))
                else {
                    continue
                }
                try Data(content.utf8).write(to: url)
            }
            let link = FileManager.default.temporaryDirectory.appendingPathComponent("link-\(UUID().uuidString)")
            defer {
                try? FileManager.default.removeItem(at: outerDirectory)
                try? FileManager.default.removeItem(at: link)
            }
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: innerDirectory)
            let innerPath = (throughLink ? link : innerDirectory).path(percentEncoded: false)
            let outerPath = outerDirectory.path(percentEncoded: false)
            let before = try Trees.read(outerDirectory)

            let results = await TestHelpers.collect(
                await directorySync(
                    left: sourceInside ? innerPath : outerPath, right: sourceInside ? outerPath : innerPath,
                    mode: mode.syncMode, deletions: mode.deletions, ignore: Ignore(patterns: [])))

            #expect(results.failed == 1 && results.count == 1)
            if case .failure(let failure) = results.first,
                case .nestedDirectories(let reportedInner, let reportedOuter) = failure.error as? DirectorySyncError
            {
                #expect(reportedInner == innerPath && reportedOuter == outerPath)
            } else {
                Issue.record("not refused as nested: \(results)")
            }
            #expect(try Trees.read(outerDirectory) == before)
            if sourceInside { try tc.event("source inside") }
            if throughLink { try tc.event("through a link") }
        }
    }

    /// A copy of 10 MiB or more reports its progress as successes for the same operation, the
    /// bytes so far rising to the file's size, and still counts as one operation: a copy
    /// of exactly 10 MiB once counted twice.
    @Test(.hegel(testCases: 6))
    func largeCopiesCountOnce() async throws {
        let chunk = 10 * 1024 * 1024
        try await property(reaching: ["reported progress"]) { tc in
            let sizes = try tc.draw(
                .array(of: .element(of: [0, 1, chunk - 1, chunk, 2 * chunk + 1]), count: 1...2), named: "sizes")
            let left = try TestHelpers.createTestDirectory(files: [:])
            let right = try TestHelpers.createTestDirectory(files: [:])
            defer {
                try? TestHelpers.cleanupTestDirectory(left)
                try? TestHelpers.cleanupTestDirectory(right)
            }
            for (index, size) in sizes.enumerated() {
                try Data(repeating: UInt8(index), count: size).write(to: left.appendingPathComponent("\(index)"))
            }

            let results = await TestHelpers.collect(
                await directorySync(
                    left: left.path(percentEncoded: false), right: right.path(percentEncoded: false),
                    mode: .oneWay, ignore: Ignore(patterns: [])))

            #expect(results.succeeded == sizes.count)
            #expect(results.failed == 0)
            #expect(results.operations.count == sizes.count)
            for (index, size) in sizes.enumerated() {
                let reports = results.compactMap { result -> Int64? in
                    guard case .success(let success) = result, success.operation.relativePath == "\(index)" else {
                        return nil
                    }
                    return success.bytesTransferred
                }
                #expect(reports.last == Int64(size))
                #expect(zip(reports, reports.dropFirst()).allSatisfy { $0 <= $1 })
                if reports.count > 1 { try tc.event("reported progress") }
            }
        }
    }

    /// Two-way sync with fuzzy matching resolves each pair the comparison makes between the
    /// pair's own two files, so each side keeps its own names, and copies every unpaired file
    /// across under its own name.
    @Test(.hegel(testCases: 200))
    func fuzzyTwoWaySyncKeepsEachSidesNames() async throws {
        try await property(reaching: ["resolved a pair"]) { tc in
            let trees = try tc.draw(DirectoryDifferenceProperties.similarTrees, named: "trees")
            let resolution = try tc.draw(
                .element(of: [ConflictResolution.keepLeft, .keepRight, .skip, .keepNewest]), named: "resolution")
            let precision = try tc.draw(.element(of: [0.5, 0.8, 0.9]), named: "matchPrecision")
            let tolerance = try tc.draw(.element(of: [0.0, 0.5]), named: "sizeTolerance")
            let setup = try Self.setUp(trees, tc)
            defer { setup.remove() }
            let leftPath = setup.left.path(percentEncoded: false)
            let rightPath = setup.right.path(percentEncoded: false)
            let ignore = Ignore(patterns: [])

            let diff = try await directoryDifference(
                left: leftPath, right: rightPath, includeOnlyInRight: .all, ignore: ignore,
                matchPrecision: precision, sizeTolerance: tolerance
            ).get()
            let results = await TestHelpers.collect(
                await directorySync(
                    left: leftPath, right: rightPath, mode: .twoWay(conflictResolution: resolution),
                    ignore: ignore, matchPrecision: precision, sizeTolerance: tolerance))

            var left = setup.leftTree
            var right = setup.rightTree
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
            #expect(results.failed == 0)
            #expect(try Trees.read(setup.left) == left)
            #expect(try Trees.read(setup.right) == right)
            if diff.modified.contains(where: { diff.matches[$0] != nil }) { try tc.event("resolved a pair") }
        }
    }

    /// A dry run changes nothing on either side, not even a folder, and plans the operations
    /// a real run on the same trees performs, in the order it performs them.
    @Test(.hegel(testCases: 200))
    func dryRunsChangeNothingAndPlanTheRealRun() async throws {
        try await property(reaching: ["planned something"]) { tc in
            let trees = try tc.draw(Trees.pair(clashes: false), named: "trees")
            let mode = try tc.draw(Self.mode, named: "mode")
            let ignore = Ignore(patterns: [])
            let dry = try Self.setUp(trees, tc)
            let real = try Self.write(trees, leftDates: dry.leftDates, rightDates: dry.rightDates)
            defer {
                dry.remove()
                real.remove()
            }

            let foldersBefore = (try Trees.folders(dry.left), try Trees.folders(dry.right))
            let planned = await Self.sync(dry, mode, ignore: ignore, dryRun: true)
            let performed = await Self.sync(real, mode, ignore: ignore)
            #expect(try Trees.folders(dry.left) == foldersBefore.0)
            #expect(try Trees.folders(dry.right) == foldersBefore.1)

            #expect(try Trees.read(dry.left) == dry.leftTree)
            #expect(try Trees.read(dry.right) == dry.rightTree)
            func summary(_ results: [OperationResult], _ setup: Setup) -> [String] {
                let leftBase = setup.left.path(percentEncoded: false)
                return results.operations.map { operation in
                    let direction = operation.left.map { $0.hasPrefix(leftBase) ? "->" : "<-" } ?? "x"
                    return "\(operation.type) \(direction) \(operation.relativePath)"
                }
            }
            #expect(summary(planned, dry) == summary(performed, real))
            if !planned.isEmpty { try tc.event("planned something") }
        }
    }
}
