import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("File system operations")
struct FileSystemTests {
    @Test("Missing items fail with the operation, the path and notFound")
    func missing() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let missing = path(directory, "missing.txt")

        #expect(
            fileAttributes(at: missing).error
                == FileSystemError(operation: .readAttributes, path: missing, reason: .notFound))
        #expect(
            fileContents(at: missing).error
                == FileSystemError(operation: .read, path: missing, reason: .notFound))
        #expect(
            removeItem(at: missing).error
                == FileSystemError(operation: .remove, path: missing, reason: .notFound))
        #expect(removeItemIfPresent(at: missing).error == nil)
    }

    @Test("Copying onto an existing file fails with alreadyExists and a readable message")
    func copyOntoExisting() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["a.txt": "a", "b.txt": "b"])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let a = path(directory, "a.txt")
        let b = path(directory, "b.txt")

        let error = try #require(copyItem(SourceFile.load(a).get(), to: b).error)
        #expect(
            error
                == FileSystemError(
                    operation: .copy, path: a, destination: b, reason: .alreadyExists))
        let message = "Could not copy \(a) to \(b): an item with that name already exists"
        #expect(error.localizedDescription == message)
        // The CLI prints errors by interpolating them
        #expect("\(error as any Error)" == message)
        #expect(try TestHelpers.readFile(at: directory.appendingPathComponent("b.txt")) == "b")
    }

    @Test("Creating a directory makes parents, accepts an existing one, and fails under a file")
    func createDirectories() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["file": ""])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }

        let nested = path(directory, "a/b/c")
        #expect(createDirectory(at: nested).error == nil)
        #expect(directoryExists(at: nested))
        #expect(createDirectory(at: nested).error == nil)

        let underFile = path(directory, "file/child")
        let error = try #require(createDirectory(at: underFile).error)
        #expect(error.operation == .createDirectory)
        #expect(error.path == underFile)
        #expect(error.reason == .notADirectory)
    }

    @Test("Reading a file without permission fails with permissionDenied")
    func permissionDenied() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["secret.txt": "x"])
        let secret = path(directory, "secret.txt")
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: secret)
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: secret)
            try? TestHelpers.cleanupTestDirectory(directory)
        }
        // Root can read anything
        guard !FileManager.default.isReadableFile(atPath: secret) else {
            return
        }

        #expect(fileContents(at: secret).error?.reason == .permissionDenied)
    }

    @Test("Moving replaces an existing file with the moved file's own metadata")
    func moveReplacing() throws {
        let directory = try TestHelpers.createTestDirectory(files: [
            "new.txt": "new", "old.txt": "old",
        ])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let new = path(directory, "new.txt")
        let old = path(directory, "old.txt")
        let date = Date(timeIntervalSince1970: 1_000_000_000)
        #expect(
            setFileAttributes(
                FileAttributes(size: 0, modificationDate: date, posixPermissions: 0o600), at: new
            )
            .error == nil)

        #expect(moveReplacingItem(at: new, to: old).error == nil)
        #expect(!fileExists(at: new))
        #expect(try TestHelpers.readFile(at: directory.appendingPathComponent("old.txt")) == "new")
        let attributes = try fileAttributes(at: old).get()
        #expect(attributes.size == 3)
        #expect(attributes.modificationDate == date)
        #expect(attributes.posixPermissions == 0o600)

        // Without a file in the way it is a plain move
        let moved = path(directory, "moved.txt")
        #expect(moveReplacingItem(at: old, to: moved).error == nil)
        #expect(regularFileExists(at: moved))
        #expect(!regularFileExists(at: directory.path(percentEncoded: false)))
    }

    @Test("Reasons come from Cocoa codes, underlying POSIX errors, or the message")
    func reasons() {
        #expect(FileSystemError.Reason(CocoaError(.fileWriteOutOfSpace)) == .outOfSpace)
        #expect(FileSystemError.Reason(POSIXError(.EROFS)) == .readOnlyVolume)
        #expect(FileSystemError.Reason(POSIXError(.EISDIR)) == .isADirectory)

        let wrapped = NSError(
            domain: NSCocoaErrorDomain, code: CocoaError.fileWriteUnknown.rawValue,
            userInfo: [NSUnderlyingErrorKey: POSIXError(.EACCES) as NSError])
        #expect(FileSystemError.Reason(wrapped) == .permissionDenied)

        let unknown = POSIXError(.EIO)
        #expect(FileSystemError.Reason(unknown) == .other(unknown.localizedDescription))
    }

    @Test("Contents are compared across chunks, to the last byte, and empty files are equal")
    func contentsEqual() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        // Larger than the 256 KB read at a time, and not a multiple of it
        let bytes = Data((0..<600_001).map { UInt8(truncatingIfNeeded: $0 &* 31) })
        func write(_ name: String, _ data: Data) throws -> String {
            let file = path(directory, name)
            try data.write(to: URL(filePath: file))
            return file
        }
        var lastChanged = bytes
        lastChanged[bytes.count - 1] ^= 1
        var firstChanged = bytes
        firstChanged[0] ^= 1

        let original = try write("original", bytes)
        let copy = try write("copy", bytes)
        let last = try write("last", lastChanged)
        let first = try write("first", firstChanged)
        let shorter = try write("shorter", bytes.dropLast())
        let empty = try write("empty", Data())
        let alsoEmpty = try write("also-empty", Data())

        #expect(try fileContentsEqual(original, copy).get())
        #expect(try !fileContentsEqual(original, last).get())
        #expect(try !fileContentsEqual(original, first).get())
        #expect(try !fileContentsEqual(original, shorter).get())
        #expect(try fileContentsEqual(empty, alsoEmpty).get())

        let missing = path(directory, "missing")
        #expect(
            fileContentsEqual(original, missing).error
                == FileSystemError(operation: .read, path: missing, reason: .notFound))
    }

    @Test("Copying contents reads and writes a chunk at a time, to the last byte")
    func chunkedCopy() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let bytes = Data((0..<(copyChunkSize * 5 / 2)).map { UInt8(truncatingIfNeeded: $0 &* 7) })
        let source = path(directory, "source")
        try bytes.write(to: URL(filePath: source))

        var chunks: [Int64] = []
        let copy = path(directory, "copy")
        #expect(
            try copyFileContents(from: source, to: copy) { chunks.append($0) }.get()
                == Int64(bytes.count))
        #expect(try Data(contentsOf: URL(filePath: copy)) == bytes)
        let megabyte = Int64(copyChunkSize)
        #expect(chunks == [megabyte, 2 * megabyte, Int64(bytes.count)])

        let empty = path(directory, "empty")
        try Data().write(to: URL(filePath: empty))
        chunks = []
        #expect(
            try copyFileContents(from: empty, to: path(directory, "empty copy")) {
                chunks.append($0)
            }.get() == 0)
        #expect(chunks.isEmpty)

        let missing = path(directory, "missing")
        #expect(
            copyFileContents(from: missing, to: path(directory, "never")).error
                == FileSystemError(operation: .read, path: missing, reason: .notFound))
        #expect(!fileExists(at: path(directory, "never")))
    }

    @Test("A new file never replaces what is at its path, a symbolic link included")
    func createOverExisting() throws {
        let directory = try TestHelpers.createTestDirectory(files: [
            "source": "new", "existing": "keep", "target": "keep too",
        ])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let link = path(directory, "link")
        try FileManager.default.createSymbolicLink(
            atPath: link, withDestinationPath: path(directory, "target"))

        for destination in [path(directory, "existing"), link] {
            #expect(
                copyFileContents(from: path(directory, "source"), to: destination).error
                    == FileSystemError(operation: .write, path: destination, reason: .alreadyExists)
            )
        }
        #expect(
            try TestHelpers.readFile(at: directory.appendingPathComponent("existing")) == "keep")
        #expect(
            try TestHelpers.readFile(at: directory.appendingPathComponent("target")) == "keep too")
    }

    @Test("Updating a file writes over its start and keeps the rest")
    func updateInPlace() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["file": "abcdef"])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }

        let withFile = openForUpdating(path(directory, "file"))
        #expect(withFile { $0.writeChunk(Data("XY".utf8)) }.error == nil)
        #expect(try TestHelpers.readFile(at: directory.appendingPathComponent("file")) == "XYcdef")
    }

    @Test("Temporary files are hidden and marked next to the destination, with its extension")
    func temporaryFileNames() throws {
        let directory = "/some/folder"
        func name(nextTo destination: String) throws -> String {
            let withTemporaryFile = temporaryFile(nextTo: "\(directory)/\(destination)")
            let path = try withTemporaryFile { .success($0) }.get()
            #expect(path.parentPath == directory)
            return (path as NSString).lastPathComponent
        }

        let track = try name(nextTo: "01 - Track.flac")
        #expect(track.hasPrefix("."))
        #expect(track.hasSuffix("\(temporaryFileMarker).flac"))
        #expect(try name(nextTo: "README").hasSuffix(temporaryFileMarker))
        #expect(try name(nextTo: "a") != (try name(nextTo: "a")))

        // A destination name as long as a name can be
        let long = try name(nextTo: String(repeating: "n", count: 251) + ".bin")
        #expect(long.hasSuffix("\(temporaryFileMarker).bin"))
        // An extension too long to keep
        let longExtension = try name(nextTo: "a." + String(repeating: "x", count: 250))
        #expect(longExtension.hasSuffix(temporaryFileMarker))
        #expect(longExtension.utf8.count <= Int(NAME_MAX))
    }

    /// Foundation on Linux traps on a one-character path, so these run there too
    @Test(
        "A path's parent is what NSString gives, a one-character path included",
        arguments: [
            ("", ""), ("/", "/"), ("//", "/"), ("a", ""), ("a/", ""), ("a//", ""), ("é", ""),
            ("e\u{301}", ""), ("ab", ""), ("/a", "/"), ("a/b", "a"), ("a/b/", "a"),
            ("/a/b", "/a"), ("x.txt/b", "x.txt"), ("a//b", "a"),
        ])
    func parentPaths(path: String, parent: String) {
        #expect(path.parentPath == parent)
        #if canImport(Darwin)
        #expect((path as NSString).deletingLastPathComponent == parent)
        #endif
    }

    private func path(_ directory: URL, _ name: String) -> String {
        directory.appendingPathComponent(name).path(percentEncoded: false)
    }
}

extension Result {
    /// The failure, if there is one
    fileprivate var error: Failure? {
        guard case .failure(let error) = self else {
            return nil
        }
        return error
    }
}

// MARK: - Properties

/// Comparing and copying file contents a chunk at a time against the bytes themselves, at
/// sizes around the chunk sizes, where the last chunk is full, short or empty.
@Suite("File contents properties", .hegel)
struct FileContentsProperties {
    static let comparisonChunk = 256 * 1024

    /// Contents built from a short drawn pattern, so large sizes cost few choices
    static func contents(sizes: [Int]) -> Gen<Data> {
        Hegel.zip(
            Gen.oneOf(Gen.element(of: sizes), Gen.int(in: 0...600)),
            Gen.bytes(count: 1...8)
        )
        .map { size, pattern in Data((0..<size).map { pattern[$0 % pattern.count] }) }
        .printed { data, printer in
            printer.text("<\(data.count) bytes, starting \(Array(data.prefix(8)))>")
        }
    }

    enum Change: Sendable, CustomStringConvertible {
        case none
        case flip(at: Int)
        case cut(Int)
        case extend(Int)

        func apply(to data: Data) -> Data {
            switch self {
                case .none: return data
                case .flip(let position):
                    guard !data.isEmpty else { return data }
                    var changed = data
                    let index = changed.startIndex + position % changed.count
                    changed[index] ^= 0x01
                    return changed
                case .cut(let count): return data.dropLast(count)
                case .extend(let count): return data + Data(repeating: data.last ?? 0, count: count)
            }
        }

        var description: String {
            switch self {
                case .none: "none"
                case .flip(let position): "flip(at: \(position))"
                case .cut(let count): "cut(\(count))"
                case .extend(let count): "extend(\(count))"
            }
        }
    }

    /// Changes at chunk boundaries and at the ends. Positions wrap around the size.
    static let change: Gen<Change> = .oneOf(
        .just(.none),
        Gen.oneOf(
            Gen.element(of: [
                0, comparisonChunk - 1, comparisonChunk, comparisonChunk + 1,
                2 * comparisonChunk - 1,
            ]),
            Gen.int(in: 0...Int(UInt32.max))
        ).map(Change.flip),
        Gen.int(in: 1...3).map(Change.cut),
        Gen.int(in: 1...3).map(Change.extend)
    )

    static func write(_ data: Data, named name: String, in directory: URL) throws -> String {
        let path = directory.appendingPathComponent(name).path(percentEncoded: false)
        try data.write(to: URL(filePath: path))
        return path
    }

    /// A path to the file, or to a symbolic link to it when `throughLink` is set
    static func path(to file: String, throughLink: Bool) throws -> String {
        guard throughLink else {
            return file
        }
        let link = file + "-link"
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: file)
        return link
    }

    /// Two files are equal exactly when their bytes are, whichever is compared first, and
    /// whether each is named directly or through a symbolic link, which is followed.
    @Test(.hegel(testCases: 150))
    func contentsAreEqualExactlyWhenTheBytesAre() throws {
        try property(reaching: ["equal", "different", "past one chunk", "through a link"]) { tc in
            let chunk = Self.comparisonChunk
            let left = try tc.draw(
                Self.contents(sizes: [0, 1, chunk - 1, chunk, chunk + 1, 2 * chunk]), named: "left")
            let change = try tc.draw(Self.change, named: "change")
            let right = change.apply(to: left)
            let links = try tc.draw(.array(of: .bool(), count: 2...2), named: "links")

            let directory = try TestHelpers.createTestDirectory(files: [:])
            defer { try? TestHelpers.cleanupTestDirectory(directory) }
            let leftPath = try Self.path(
                to: Self.write(left, named: "left", in: directory), throughLink: links[0])
            let rightPath = try Self.path(
                to: Self.write(right, named: "right", in: directory), throughLink: links[1])

            #expect(fileContentsEqual(leftPath, rightPath) == .success(left == right))
            #expect(fileContentsEqual(rightPath, leftPath) == .success(left == right))
            try tc.event(left == right ? "equal" : "different")
            if left.count > chunk { try tc.event("past one chunk") }
            if links.contains(true) { try tc.event("through a link") }
        }
    }

    /// A copy holds the source's bytes, and the count that it returns is the size. Progress only
    /// goes up, never past the size, and ends at it.
    @Test(.hegel(testCases: 100))
    func copiesHoldTheSameBytes() throws {
        try property(reaching: ["several chunks"]) { tc in
            let chunk = copyChunkSize
            let source = try tc.draw(
                Self.contents(sizes: [0, 1, chunk - 1, chunk, chunk + 1, 2 * chunk + 1]),
                named: "source")

            let directory = try TestHelpers.createTestDirectory(files: [:])
            defer { try? TestHelpers.cleanupTestDirectory(directory) }
            let sourcePath = try Self.write(source, named: "source", in: directory)
            let destination = directory.appendingPathComponent("copy").path(percentEncoded: false)

            var progress: [Int64] = []
            let copied = copyFileContents(from: sourcePath, to: destination) { progress.append($0) }

            #expect(copied == .success(Int64(source.count)))
            #expect(try Data(contentsOf: URL(filePath: destination)) == source)
            #expect(zip(progress, progress.dropFirst()).allSatisfy { $0 < $1 }, "\(progress)")
            #expect(progress.last == (source.isEmpty ? nil : Int64(source.count)), "\(progress)")
            if progress.count > 1 { try tc.event("several chunks") }
        }
    }

    /// What can already be at a copy's destination
    enum Taken: CaseIterable, Sendable {
        case file, linkToFile, danglingLink, folder
    }

    /// Copying onto a path that is taken fails as already existing, and leaves what is there
    /// alone: a file, a folder, or a symbolic link, dangling or not, whose target keeps its
    /// bytes and a dangling one stays missing.
    @Test(.hegel(testCases: 100))
    func copiesNeverReplaceAFile() throws {
        try property(reaching: ["file", "linkToFile", "danglingLink", "folder"]) { tc in
            let source = try tc.draw(Self.contents(sizes: [0, 1, 100]), named: "source")
            let existing = try tc.draw(Self.contents(sizes: [0, 1, 100]), named: "existing")
            let taken = try tc.draw(.element(of: Taken.allCases), named: "taken")

            let directory = try TestHelpers.createTestDirectory(files: [:])
            defer { try? TestHelpers.cleanupTestDirectory(directory) }
            let sourcePath = try Self.write(source, named: "source", in: directory)
            let destination = directory.appendingPathComponent("copy").path(percentEncoded: false)
            let target = directory.appendingPathComponent("target").path(percentEncoded: false)
            let manager = FileManager.default
            switch taken {
                case .file:
                    try existing.write(to: URL(filePath: destination))
                case .linkToFile:
                    try existing.write(to: URL(filePath: target))
                    try manager.createSymbolicLink(atPath: destination, withDestinationPath: target)
                case .danglingLink:
                    try manager.createSymbolicLink(atPath: destination, withDestinationPath: target)
                case .folder:
                    try manager.createDirectory(
                        atPath: destination, withIntermediateDirectories: false)
            }

            let copied = copyFileContents(from: sourcePath, to: destination)

            #expect(
                copied
                    == .failure(
                        FileSystemError(
                            operation: .write, path: destination, reason: .alreadyExists)))
            switch taken {
                case .file:
                    #expect(try Data(contentsOf: URL(filePath: destination)) == existing)
                case .linkToFile:
                    #expect(try manager.destinationOfSymbolicLink(atPath: destination) == target)
                    #expect(try Data(contentsOf: URL(filePath: target)) == existing)
                case .danglingLink:
                    #expect(try manager.destinationOfSymbolicLink(atPath: destination) == target)
                    #expect(!manager.fileExists(atPath: target))
                case .folder:
                    #expect(try manager.contentsOfDirectory(atPath: destination).isEmpty)
            }
            try tc.event("\(taken)")
        }
    }
}

@Suite("Files on the disk")
struct StoreOnDiskTests {
    @Test("A file goes to the disk, and a missing file is an error")
    func store() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["a.txt": "a", "empty": ""])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        for name in ["a.txt", "empty"] {
            try storeOnDisk(directory.appending(path: name).path(percentEncoded: false)).get()
        }
        #expect(throws: FileSystemError.self) {
            try storeOnDisk(directory.appending(path: "none").path(percentEncoded: false)).get()
        }
    }

    @Test(
        "A copy that its owner cannot read still replaces the old file",
        .enabled(if: Closed.canClose))
    func unreadableCopy() throws {
        let directory = try TestHelpers.createTestDirectory(files: ["new": "new", "old": "old"])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        let (new, old) = (
            directory.appending(path: "new").path(percentEncoded: false),
            directory.appending(path: "old").path(percentEncoded: false)
        )
        #expect(chmod(new, 0) == 0)
        try moveReplacingItem(at: new, to: old).get()
        #expect(chmod(old, 0o600) == 0)
        #expect(try TestHelpers.contents(of: directory) == ["old": Data("new".utf8)])
    }
}
