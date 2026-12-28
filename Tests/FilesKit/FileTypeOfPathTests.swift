import FileType
import Foundation
import Testing

@testable import FilesKit

@Suite("The type of a file at a path")
struct FileTypeOfPathTests {
    @Test("The content decides the type, and not the name")
    func contentDecides() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "photo.wav")

        try Data("fLaC".utf8).write(to: file)
        #expect(fileType(at: file.path(percentEncoded: false)) == .success(.flac))
        try Data("no known type".utf8).write(to: file)
        #expect(fileType(at: file.path(percentEncoded: false)) == .success(nil))
    }

    @Test("A path without a readable file is an error with the reason of the system")
    func unreadable() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? FileManager.default.removeItem(at: directory) }

        let missing = directory.appending(path: "missing.wav").path(percentEncoded: false)
        #expect(
            fileType(at: missing)
                == .failure(
                    FileSystemError(
                        operation: .read, path: missing, reason: .init(POSIXError(.ENOENT)))))
        let folder = directory.path(percentEncoded: false)
        #expect(
            fileType(at: folder)
                == .failure(
                    FileSystemError(
                        operation: .read, path: folder, reason: .other("it is not a file"))))
    }
}
