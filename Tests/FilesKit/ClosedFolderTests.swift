import Foundation
import Hegel
import HegelTesting
import Testing

@testable import FilesKit
@testable import files

/// A folder or a file that nobody can read while a test runs
enum Closed {
    /// The rights of a file don't stop root, so there is nothing to test there
    static var canClose: Bool { geteuid() != 0 }

    static func with<Value>(_ urls: [URL], _ body: () async throws -> Value) async throws -> Value {
        // The deepest first, as nobody can reach a folder in a closed one
        let paths = urls.map { $0.path(percentEncoded: false) }.sorted { $0.count > $1.count }
        defer { paths.reversed().forEach { chmod($0, 0o700) } }
        paths.forEach { chmod($0, 0) }
        return try await body()
    }
}

@Suite("Folders and settings that nobody can read", .enabled(if: Closed.canClose))
struct ClosedFolderTests {
    static let tree = ["x.txt", "sub/y.txt", "sub/deep/z.txt"]
        .reduce(into: [String: Data]()) { $0[$1] = Data($1.utf8) }
    static let old = ["gone/old.txt": Data("old".utf8), "sub/own.txt": Data("own".utf8)]

    @Test("A mirror leaves what a closed folder of the source has in the destination")
    func closedSourceFolder() async throws {
        try await Sides.with(left: Self.tree, right: Self.tree.merging(Self.old) { $1 }) { sides in
            let results = try await Closed.with([sides.left.appending(path: "sub")]) {
                await sides.sync(PathPatterns(), deletions: true)
            }
            let skipped = results.operations.filter { $0.type == .skip }
            #expect(skipped.map(\.relativePath) == ["sub"])
            #expect(
                skipped.first?.reason == "the folder cannot be listed: permission denied")
            #expect(
                results.operations.filter { $0.type == .delete }.map(\.relativePath)
                    == ["gone/old.txt"])
            var kept = Self.tree
            kept["sub/own.txt"] = Self.old["sub/own.txt"]
            #expect(try TestHelpers.contents(of: sides.right) == kept)
        }
    }

    @Test(
        "A closed folder is found by any spelling that the volume takes as its name",
        .enabled(if: Trees.caseInsensitive))
    func otherCase() async throws {
        let right = ["SUB/own.txt": Data("own".utf8), "SUB/y.txt": Data("other".utf8)]
        for closedSide in [\Sides.left, \Sides.right] {
            try await Sides.with(left: Self.tree, right: right) { sides in
                let folder = sides[keyPath: closedSide].appending(path: "sub")
                let results = try await Closed.with([folder]) {
                    await sides.sync(PathPatterns(), deletions: true)
                }
                #expect(results.failed == 0)
                #expect(
                    try TestHelpers.contents(of: sides.right)
                        == right.merging(["x.txt": Data("x.txt".utf8)]) { $1 })
            }
        }
    }

    @Test("With patterns, a closed folder holds back every deletion, on the source's side only")
    func patterns() async throws {
        let patterns = try PathPatterns.image("{year}/{file}")
        let right = Self.tree.merging(Self.old) { $1 }
        for closedSide in [\Sides.left, \Sides.right] {
            try await Sides.with(left: Self.tree, right: right) { sides in
                let folder = sides[keyPath: closedSide].appending(path: "sub")
                let results = try await Closed.with([folder]) {
                    await sides.sync(patterns, deletions: true)
                }
                let isHeldBack = closedSide == \Sides.left
                #expect(results.operations.contains { $0.relativePath == "." } == isHeldBack)
                #expect(
                    try TestHelpers.contents(of: sides.right)["gone/old.txt"]
                        == (isHeldBack ? Self.old["gone/old.txt"] : nil))
            }
        }
    }

    @Test("A closed source or destination is an error, and no empty folder")
    func closedRoot() async throws {
        for closedSide in [\Sides.left, \Sides.right] {
            try await Sides.with(left: Self.tree, right: Self.tree) { sides in
                let root = sides[keyPath: closedSide]
                let (results, difference) = try await Closed.with([root]) {
                    (
                        await sides.sync(PathPatterns(), deletions: true),
                        await directoryDifference(
                            left: sides.leftPath, right: sides.rightPath,
                            ignore: Ignore(patterns: []))
                    )
                }
                #expect(results.count == 1 && results.failed == 1)
                #expect(throws: DirectoryDifferenceError.self) { try difference.get() }
                #expect(try TestHelpers.contents(of: sides.right) == Self.tree)
            }
        }
    }

    @Test(
        "The error of a closed source is there once", arguments: ["cp", "sync"],
        [[], ["--dry-run"]])
    func closedRootText(command: String, flags: [String]) async throws {
        try await Sides.with(left: Self.tree) { sides in
            let result = try await Closed.with([sides.left]) {
                try TestHelpers.runFiles(
                    [command, sides.leftPath, sides.rightPath, "--no-config", "--no-ignore"]
                        + flags, in: sides.right)
            }
            let text = String(decoding: result.stdout, as: UTF8.self)
            #expect(result.status == 1)
            #expect(text.contains("  ✗ Access denied: "))
            #expect(text.components(separatedBy: "cannot be listed: permission denied").count == 2)
        }
    }

    @Test("Two-way sync copies nothing into a closed folder")
    func twoWay() async throws {
        try await Sides.with(left: Self.tree, right: Self.tree.merging(Self.old) { $1 }) { sides in
            let results = try await Closed.with([sides.left.appending(path: "sub")]) {
                await TestHelpers.collect(
                    await directorySync(
                        left: sides.leftPath, right: sides.rightPath,
                        mode: .twoWay(conflictResolution: .keepNewest),
                        ignore: Ignore(patterns: [])))
            }
            #expect(results.failed == 0)
            #expect(
                results.operations.map(\.relativePath).sorted() == ["gone/old.txt", "sub"])
        }
    }

    @Test("An ignored folder that is closed is no news")
    func ignored() async throws {
        try await Sides.with(left: Self.tree, right: Self.tree) { sides in
            for pattern in ["sub/", "sub"] {
                let results = try await Closed.with([sides.left.appending(path: "sub")]) {
                    await sides.sync(PathPatterns(), deletions: true, ignore: [pattern])
                }
                #expect(results.isEmpty)
            }
        }
    }

    @Test(
        "A run stops at a .files or a .filesignore that it can't read, and names the way out",
        arguments: ["cp", "sync", "compare"], [".files", ".filesignore"])
    func settings(command: String, name: String) async throws {
        let flag = name == ".files" ? "--no-config" : "--no-ignore"
        var right = Self.tree
        right[name] = Data(name == ".files" ? "dryRun = true".utf8 : "own.txt".utf8)
        let arguments = command == "sync" ? ["--deletions"] : []
        try await Sides.with(left: Self.tree, right: right) { sides in
            func run(_ more: [String]) throws -> (status: Int32, stderr: String) {
                let result = try TestHelpers.runFiles(
                    [command, sides.leftPath, sides.rightPath] + arguments + more, in: sides.left)
                return (result.status, result.stderr)
            }
            try await Closed.with([sides.right.appending(path: name)]) {
                let stopped = try run([])
                #expect(stopped.status == 2)
                #expect(
                    stopped.stderr.contains(
                        "/\(name): the file cannot be read: permission denied\n"
                            + "Use \(flag) to run without a \(name)\n"))
                #expect(try run([flag]).status == 0)
            }
        }
    }

    @Test("A closed folder has unknown settings, and not none", arguments: ["check", "cp", "sync"])
    func settingsInClosedFolder(command: String) async throws {
        try await Sides.with(left: Self.tree, right: [".files": Data("dryRun = true".utf8)]) {
            sides in
            let arguments =
                command == "check" ? [sides.rightPath] : [sides.leftPath, sides.rightPath]
            try await Closed.with([sides.right]) {
                let result = try TestHelpers.runFiles([command] + arguments, in: sides.left)
                #expect(result.status == 2)
                #expect(
                    (String(decoding: result.stdout, as: UTF8.self) + result.stderr)
                        .contains("the file cannot be read: permission denied"))
            }
        }
    }

    @Test("The library stops too, if it loads the ignore patterns itself")
    func libraryLoadsPatterns() async throws {
        var right = Self.tree
        right[".filesignore"] = Data("own.txt".utf8)
        try await Sides.with(left: Self.tree, right: right) { sides in
            let file = sides.right.appending(path: ".filesignore")
            let results = try await Closed.with([file]) {
                await TestHelpers.collect(
                    await directorySync(
                        left: sides.leftPath, right: sides.rightPath, mode: .oneWay, deletions: true
                    ))
            }
            #expect(results.count == 1 && results.failed == 1)
        }
    }
}

@Suite("Why a file cannot be read")
struct ReadingProblemTests {
    @Test("A folder in the place of a .files or a .filesignore is none")
    func folders() async throws {
        try await Sides.with(left: [".files/a": Data(), ".filesignore/a": Data()]) { sides in
            #expect(await Config.read(from: joinPath(sides.leftPath, ".files")) == nil)
            #expect(await Config.read(from: joinPath(sides.leftPath, "none/.files")) == nil)
            #expect(itemKind(at: joinPath(sides.leftPath, ".files")) == .folder)
            let ignore = await Ignore.load(leftPath: sides.leftPath, rightPath: sides.rightPath)
            #expect(ignore.errors.isEmpty)
        }
    }

    #if os(macOS)
    /// macOS gives EPERM for what its privacy settings block, and EACCES for the rights of a file
    @Test("The privacy settings of macOS have a message of their own, at any depth")
    func privacy() {
        func error(_ code: Int32) -> NSError {
            NSError(domain: NSPOSIXErrorDomain, code: Int(code))
        }
        func reading(_ code: Int32) -> NSError {
            NSError(
                domain: NSCocoaErrorDomain, code: CocoaError.fileReadNoPermission.rawValue,
                userInfo: [NSUnderlyingErrorKey: error(code)])
        }
        for error in [error(EPERM), reading(EPERM)] {
            #expect(readingProblem(error).contains("System Settings, Privacy & Security"))
        }
        for error in [error(EACCES), reading(EACCES)] {
            #expect(readingProblem(error) == "permission denied")
        }
    }
    #endif
}

@Suite("Closed folder properties", .hegel, .enabled(if: Closed.canClose))
struct ClosedFolderProperties {
    static let folders = ["a", "a/b", "a/b/a", "b", "b/a"]

    /// Each folder, and the tree itself, holds up to two files
    static let tree = Gen<[String: Data]> { tc in
        let paths = ([""] + folders.map { $0 + "/" }).flatMap { [$0 + "x", $0 + "y"] }
        return try paths.reduce(into: [:]) { tree, path in
            switch try tc.draw(.int(in: 0...2)) {
                case 0: break
                case let content: tree[path] = Data("\(content)".utf8)
            }
        }
    }

    /// A mirror changes nothing where one of the sides can't be listed, and makes the rest of
    /// the right equal to the left
    @Test(.hegel(testCases: 150))
    func mirror() async throws {
        try await property(
            reaching: ["kept a file only on the right", "deleted a file", "closed in closed"]
        ) { tc in
            let left = try tc.draw(Self.tree, named: "left")
            let right = try tc.draw(Self.tree, named: "right")
            let folders = Gen.array(of: .element(of: Self.folders), count: 0...2)
            let closed = (
                left: try tc.draw(folders, named: "closed left"),
                right: try tc.draw(folders, named: "closed right")
            )
            try await Sides.with(left: left, right: right) { sides in
                let urls =
                    closed.left.map { sides.left.appending(path: $0) }
                    + closed.right.map { sides.right.appending(path: $0) }
                let there = Set(urls).filter { itemKind(at: $0.path(percentEncoded: false)) != nil }
                let roots = Set(there.map { $0.path(percentEncoded: false) })
                let results = try await Closed.with(Array(there)) {
                    await sides.sync(PathPatterns(), deletions: true)
                }
                #expect(results.failed == 0)

                func isClosed(_ path: String) -> Bool {
                    Trees.ancestors(path).contains { folder in
                        roots.contains(joinPath(sides.leftPath, folder))
                            || roots.contains(joinPath(sides.rightPath, folder))
                    }
                }
                var expected = left.filter { !isClosed($0.key) }
                expected.merge(right.filter { isClosed($0.key) }) { $1 }
                #expect(try TestHelpers.contents(of: sides.right) == expected)
                #expect(try TestHelpers.contents(of: sides.left) == left)

                let onlyRight = right.keys.filter { left[$0] == nil }
                if onlyRight.contains(where: isClosed) {
                    try tc.event("kept a file only on the right")
                }
                if !onlyRight.allSatisfy(isClosed) { try tc.event("deleted a file") }
                if roots.contains(where: { root in roots.contains { $0.hasPrefix(root + "/") } }) {
                    try tc.event("closed in closed")
                }
            }
        }
    }
}
