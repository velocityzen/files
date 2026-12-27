// Hegel runs on macOS and Linux only
#if os(macOS) || os(Linux)

import Foundation
import HegelTesting
import Testing

@testable import FilesKit

/// The rules of a `.filesignore` against the ones of Git, which the README promises
@Suite("Ignore rules and Git", .hegel)
struct GitIgnoreProperties {
    /// All folders and files of a small tree, with the same few names at each level
    private static let paths: [(path: String, isDirectory: Bool)] = {
        let folders = (0..<3).reduce(into: [[""]]) { levels, _ in
            levels.append(levels.last!.flatMap { folder in ["a/", "b/"].map { folder + $0 } })
        }.flatMap(\.self)
        return folders.dropFirst().map { (String($0.dropLast()), true) }
            + folders.flatMap { folder in ["ab", "x"].map { (folder + $0, false) } }
    }()

    private static let rule: Gen<String> = Gen { tc in
        let name = Gen<String>.element(of: ["a", "b", "ab", "x", "*", "?", "**", "a*", "*b"])
        let names = try tc.draw(.array(of: name, count: 1...4))
        let isNegation = try tc.draw(.bool(probability: 0.2))
        let isRooted = try tc.draw(.bool(probability: 0.2))
        let isFolder = try tc.draw(.bool(probability: 0.2))
        return (isNegation ? "!" : "") + (isRooted ? "/" : "") + names.joined(separator: "/")
            + (isFolder ? "/" : "")
    }

    private static func git(_ arguments: [String], in directory: URL) throws -> Data {
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = ["git", "-c", "core.ignoreCase=false"] + arguments
        process.currentDirectoryURL = directory
        process.environment = ProcessInfo.processInfo.environment
            .merging(["GIT_CONFIG_GLOBAL": "/dev/null", "GIT_CONFIG_NOSYSTEM": "1"]) { $1 }
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        // `check-ignore` gives 1 if no path is ignored
        #expect(process.terminationReason == .exit && process.terminationStatus <= 1)
        return data
    }

    /// Files ignores exactly the paths that Git ignores.
    /// Differential: `git check-ignore` on the same rules and the same tree.
    @Test(.hegel(testCases: 200))
    func rulesWorkAsInGit() throws {
        let directory = try TestHelpers.createTestDirectory(files: [:])
        defer { try? TestHelpers.cleanupTestDirectory(directory) }
        for (path, isDirectory) in Self.paths {
            let item = directory.appending(path: path)
            if isDirectory {
                try FileManager.default.createDirectory(
                    at: item, withIntermediateDirectories: true)
            } else {
                try Data().write(to: item)
            }
        }
        _ = try Self.git(["init", "--quiet"], in: directory)
        let rulesFile = directory.appending(path: ".git/info/exclude")
        try FileManager.default.createDirectory(
            at: rulesFile.deletingLastPathComponent(), withIntermediateDirectories: true)

        try property(
            examples: [
                ["rules": ["a/x"]], ["rules": ["**/a/x"]], ["rules": ["a/b/"]],
                // All files except those in one folder
                ["rules": ["/*", "!/a/"]],
                // The folder is included again, but not a file in it that has a rule of its own
                ["rules": ["x", "!a"]],
            ],
            reaching: ["a slash in the middle", "some ignored", "a negation"]
        ) { tc in
            let rules = try tc.draw(.array(of: Self.rule, count: 1...3), named: "rules")
            try Data(rules.joined(separator: "\n").utf8).write(to: rulesFile)
            let output = try Self.git(
                ["check-ignore", "--no-index"] + Self.paths.map(\.path), in: directory)
            let expected = Set(
                String(decoding: output, as: UTF8.self).split(separator: "\n").map(String.init))

            let ignore = Ignore(patterns: rules)
            let ignored = Self.paths.filter { ignore.shouldIgnore($0, isDirectory: $1) }
            #expect(Set(ignored.map(\.path)) == expected)

            if rules.contains(where: { $0.dropFirst().dropLast().contains("/") }) {
                try tc.event("a slash in the middle")
            }
            if !expected.isEmpty, expected.count < Self.paths.count {
                try tc.event("some ignored")
            }
            if rules.contains(where: { $0.hasPrefix("!") }) { try tc.event("a negation") }
        }
    }
}

#endif
