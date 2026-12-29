import Foundation
import Testing

@testable import FilesKit

@Suite("Copy safety")
struct CopySafetyTests {
    /// Size just over the threshold where copies switch to chunked streaming
    let largeFileSize = minSizeToChunk + copyChunkSize

    @Test("A failed update leaves the destination file intact")
    func failedUpdateKeepsDestination() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: ["a.txt": "new content"])
        let rightDir = try TestHelpers.createTestDirectory(files: ["a.txt": "old but precious"])

        let source = leftDir.appendingPathComponent("a.txt").path(percentEncoded: false)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: source)

        defer {
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o644], ofItemAtPath: source)
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        // Permissions don't stop root, so there is nothing to test there
        guard !FileManager.default.isReadableFile(atPath: source) else {
            return
        }

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                mode: .oneWay,
                ignore: Ignore(patterns: [])
            ))

        #expect(results.failed == 1)
        #expect(
            try TestHelpers.readFile(at: rightDir.appendingPathComponent("a.txt"))
                == "old but precious")
        #expect(try TestHelpers.leftoverTempFiles(in: rightDir).isEmpty)
    }

    /// Without cloning, each copy goes through a temporary file whose name must still fit
    @Test(
        "Files with names near the length limit are copied, small and large, cloned or not",
        arguments: [false, true], [true, false])
    func longNames(large: Bool, cloning: Bool) async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: [:])
        let rightDir = try TestHelpers.createTestDirectory(files: [:])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        // 250 bytes leaves no room to add anything to the name
        let name = String(repeating: "n", count: 246) + ".bin"
        let content = Data(repeating: 5, count: large ? largeFileSize : 10)
        try content.write(to: leftDir.appendingPathComponent(name))

        let results = await Cloning.$isEnabled.withValue(cloning) {
            await TestHelpers.collect(
                await directorySync(
                    left: leftDir.path(percentEncoded: false),
                    right: rightDir.path(percentEncoded: false),
                    mode: .oneWay,
                    ignore: Ignore(patterns: [])
                ))
        }

        #expect(results.failed == 0)
        #expect(try Data(contentsOf: rightDir.appendingPathComponent(name)) == content)
        #expect(try TestHelpers.leftoverTempFiles(in: rightDir).isEmpty)
    }

    @Test("Show-more-right sync reports extra files only in the source's leaf folders")
    func showMoreRightInfoOperations() async throws {
        let leftDir = try TestHelpers.createTestDirectory(files: ["photos/a.jpg": "a"])
        let rightDir = try TestHelpers.createTestDirectory(files: [
            "photos/a.jpg": "a",
            "photos/extra.jpg": "extra",
            "other/x.txt": "x",
        ])

        defer {
            try? TestHelpers.cleanupTestDirectory(leftDir)
            try? TestHelpers.cleanupTestDirectory(rightDir)
        }

        let results = await TestHelpers.collect(
            await directorySync(
                left: leftDir.path(percentEncoded: false),
                right: rightDir.path(percentEncoded: false),
                mode: .oneWay,
                showMoreRight: true,
                ignore: Ignore(patterns: [])
            ))

        #expect(results.failed == 0)
        #expect(results.operations.map(\.relativePath) == ["photos/extra.jpg"])
        #expect(results.operations.first?.type == .info)
        #expect(TestHelpers.fileExists(at: rightDir.appendingPathComponent("photos/extra.jpg")))
    }
}
