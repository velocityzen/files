import Foundation
import Testing

@testable import FilesKit

@Suite("Attributes of copies")
struct CopyAttributesTests {
    /// A way in which a sync makes the new file
    enum Way: CaseIterable {
        /// There is no file at the destination
        case new
        /// The new file replaces a file with the same name
        case update
        /// A mirror changes the letter case of the name, or replaces a file with a similar name
        case otherName
        /// A mirror replaces two files that are in the way of each other
        case blocked
    }

    struct Case: CustomTestStringConvertible, Sendable {
        let way: Way
        let isLarge: Bool
        let cloning: Bool

        var testDescription: String {
            "\(way), \(isLarge ? "large" : "small"), \(cloning ? "cloned" : "copied")"
        }
    }

    static let cases = Way.allCases.flatMap { way in
        [false, true].flatMap { isLarge in
            [false, true].map { Case(way: way, isLarge: isLarge, cloning: $0) }
        }
    }
    static let date = Date(timeIntervalSince1970: 1_577_836_800)

    @Test("Each copy keeps the permissions and the date", arguments: cases)
    func permissionsAndDate(_ example: Case) async throws {
        try await sync(example, prepare: { _ in }) { copy in
            let attributes = try FileManager.default.attributesOfItem(atPath: copy)
            #expect(attributes[.posixPermissions] as? Int == 0o751)
            #expect(attributes[.modificationDate] as? Date == Self.date)
        }
    }

    #if canImport(Darwin)
    @Test(
        "Each copy keeps its extended attributes, access control list and flags", arguments: cases)
    func allAttributes(_ example: Case) async throws {
        try await sync(
            example,
            prepare: { source in
                #expect(setxattr(source, "com.example.note", "kept", 4, 0, 0) == 0)
                #expect(setxattr(source, "com.apple.ResourceFork", "fork", 4, 0, 0) == 0)
                // Nobody can delete or move the file
                try setAccessControlList("everyone:12:deny:delete", of: source)
                #expect(chflags(source, UInt32(UF_HIDDEN | UF_IMMUTABLE)) == 0)
            }
        ) { copy in
            var info = stat()
            #expect(lstat(copy, &info) == 0)
            #expect(info.st_flags & UInt32(UF_HIDDEN) != 0)
            #expect(info.st_flags & UInt32(UF_IMMUTABLE) != 0)
            #expect(attribute("com.example.note", of: copy) == "kept")
            #expect(attribute("com.apple.ResourceFork", of: copy) == "fork")
            #expect(accessControlList(of: copy)?.contains("everyone:12:deny:delete") == true)
        }
    }

    @Test("A locked destination stays as it is, and there is no temporary file")
    func lockedDestination() async throws {
        let left = try TestHelpers.createTestDirectory(files: ["a": "new"])
        let right = try TestHelpers.createTestDirectory(files: ["a": "old text"])
        defer { remove([left, right]) }
        #expect(chflags(right.path(percentEncoded: false) + "/a", UInt32(UF_IMMUTABLE)) == 0)

        let results = await mirror(left, right, precision: 1)

        #expect(results.failed == 1)
        #expect(try Trees.read(right) == ["a": "old text"])
        #expect(try TestHelpers.leftoverTempFiles(in: right).isEmpty)
    }

    private func attribute(_ name: String, of path: String) -> String? {
        var value = [UInt8](repeating: 0, count: 16)
        let count = getxattr(path, name, &value, value.count, 0, 0)
        return count < 0 ? nil : String(decoding: value.prefix(count), as: UTF8.self)
    }

    private func setAccessControlList(_ entry: String, of path: String) throws {
        let group = "group:ABCDEFAB-CDEF-ABCD-EFAB-CDEF0000000C"
        let list = try #require(acl_from_text("!#acl 1\n\(group):\(entry)\n"))
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        #expect(acl_set_file(path, ACL_TYPE_EXTENDED, list) == 0)
    }

    private func accessControlList(of path: String) -> String? {
        guard let list = acl_get_file(path, ACL_TYPE_EXTENDED) else { return nil }
        defer { acl_free(UnsafeMutableRawPointer(list)) }
        guard let text = acl_to_text(list, nil) else { return nil }
        defer { acl_free(UnsafeMutableRawPointer(text)) }
        return String(cString: text)
    }
    #endif

    // MARK: - Helpers

    /// Makes the copies of one case, and passes each one to the check
    private func sync(
        _ example: Case, prepare: (String) throws -> Void, check: (String) throws -> Void
    ) async throws {
        let (new, old, precision): ([String], [String], Double) =
            switch example.way {
                case .new: (["a.txt"], [], 1)
                case .update: (["a.txt"], ["a.txt"], 1)
                case .otherName: (["a.txt", "track01"], ["A.TXT", "track1"], 0.8)
                case .blocked: (["track/track01"], ["track"], 0.5)
            }
        let content = Data(repeating: 9, count: example.isLarge ? Int(minSizeToChunk) + 1 : 100)
        let left = try TestHelpers.createTestDirectory(
            data: Dictionary(uniqueKeysWithValues: new.map { ($0, content) }))
        let right = try TestHelpers.createTestDirectory(
            data: Dictionary(uniqueKeysWithValues: old.map { ($0, Data("old".utf8)) }))
        defer { remove([left, right]) }
        for path in new {
            let source = left.appending(path: path).path(percentEncoded: false)
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o751, .modificationDate: Self.date], ofItemAtPath: source)
            try prepare(source)
        }

        let results = await Cloning.$isEnabled.withValue(example.cloning) {
            await mirror(left, right, precision: precision)
        }

        #expect(results.failed == 0, "\(results.failedOperations.map(\.error))")
        #expect(Set(try TestHelpers.contents(of: right).keys) == Set(new))
        #expect(try TestHelpers.leftoverTempFiles(in: right).isEmpty)
        for path in new {
            let copy = right.appending(path: path)
            #expect(try Data(contentsOf: copy) == content)
            try check(copy.path(percentEncoded: false))
        }
    }

    private func mirror(_ left: URL, _ right: URL, precision: Double) async -> [OperationResult] {
        await TestHelpers.collect(
            await directorySync(
                left: left.path(percentEncoded: false), right: right.path(percentEncoded: false),
                mode: .oneWay, deletions: true, ignore: Ignore(patterns: []),
                matchPrecision: precision))
    }

    /// Deletes directories, also if they contain protected files
    private func remove(_ directories: [URL]) {
        for directory in directories {
            for path
                in (try? FileManager.default.subpathsOfDirectory(
                    atPath: directory.path(percentEncoded: false))) ?? []
            {
                _ = removeProtection(
                    at: directory.appending(path: path).path(percentEncoded: false))
            }
            try? TestHelpers.cleanupTestDirectory(directory)
        }
    }
}
