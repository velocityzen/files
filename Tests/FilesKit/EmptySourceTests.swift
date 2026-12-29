import Foundation
import Testing

@testable import FilesKit

@Suite("Mirror of an empty source")
struct EmptySourceTests {
    static let full = ["a.txt": Data("a".utf8), "sub/b.txt": Data("b".utf8)]

    /// Sources without files that a mirror can use
    enum Source: CaseIterable {
        case empty, onlyFolders, onlyIgnoredFiles, onlyLink

        func fill(_ directory: URL) throws {
            switch self {
                case .empty: break
                case .onlyFolders:
                    try FileManager.default.createDirectory(
                        at: directory.appending(path: "x/y"), withIntermediateDirectories: true)
                case .onlyIgnoredFiles:
                    try Data("*.tmp".utf8).write(to: directory.appending(path: ".filesignore"))
                    try Data("x".utf8).write(to: directory.appending(path: "x.tmp"))
                case .onlyLink:
                    try FileManager.default.createSymbolicLink(
                        atPath: directory.appending(path: "link").path(percentEncoded: false),
                        withDestinationPath: "/")
            }
        }
    }

    private func run(_ sides: Sides, _ options: [String]) throws -> (
        status: Int32, text: String, errors: String
    ) {
        let result = try TestHelpers.runFiles(
            ["sync", sides.leftPath, sides.rightPath, "--deletions"] + options, in: sides.right)
        return (result.status, String(decoding: result.stdout, as: UTF8.self), result.stderr)
    }

    @Test("The mirror stops before the first change", arguments: Source.allCases, [false, true])
    func stops(source: Source, dryRun: Bool) async throws {
        try await Sides.with(left: [:], right: Self.full) { sides in
            try source.fill(sides.left)

            let result = try run(sides, dryRun ? ["--dry-run"] : [])

            #expect(result.status == 1)
            #expect(result.text.contains("has no files, and a mirror of it deletes 2 file(s)"))
            #expect(result.errors.contains("--allow-empty-source"))
            #expect(try TestHelpers.contents(of: sides.right) == Self.full)
        }
    }

    @Test("With the option, the mirror deletes all files", arguments: [false, true])
    func allowed(dryRun: Bool) async throws {
        try await Sides.with(left: [:], right: Self.full) { sides in
            let result = try run(
                sides, ["--allow-empty-source"] + (dryRun ? ["--dry-run"] : []))

            #expect(result.status == 0)
            #expect(result.text.contains("Delete (2)"))
            let expected = dryRun ? Self.full : [:]
            #expect(try TestHelpers.contents(of: sides.right) == expected)
        }
    }

    @Test("An empty destination has nothing to lose")
    func emptyDestination() async throws {
        try await Sides.with(left: [:]) { sides in
            let result = try run(sides, [])
            #expect(result.status == 0)
            #expect(result.text.contains("No operations needed"))
        }
    }

    @Test("A source with one file is a usual mirror")
    func oneFile() async throws {
        let left = ["new.txt": Data("new".utf8)]
        try await Sides.with(left: left, right: Self.full) { sides in
            let result = try run(sides, [])
            #expect(result.status == 0)
            #expect(try TestHelpers.contents(of: sides.right) == left)
        }
    }

    @Test("A setting in the .files of the destination cannot allow it")
    func setting() async throws {
        try await Sides.with(left: [:], right: Self.full) { sides in
            try Data("allowEmptySource = true".utf8)
                .write(to: sides.right.appending(path: ".files"))
            let result = try run(sides, [])
            #expect(result.status == 1)
        }
    }

    @Test(
        "A copy and a two-way sync delete nothing, so they do not stop", arguments: [false, true])
    func otherModes(twoWay: Bool) async throws {
        try await Sides.with(left: [:], right: Self.full) { sides in
            let results = await TestHelpers.collect(
                await directorySync(
                    left: sides.leftPath, right: sides.rightPath,
                    mode: twoWay ? .twoWay(conflictResolution: .keepNewest) : .oneWay,
                    deletions: twoWay))
            #expect(results.failed == 0)
            let content = try TestHelpers.contents(of: sides.right)
            #expect(content == Self.full)
        }
    }
}
