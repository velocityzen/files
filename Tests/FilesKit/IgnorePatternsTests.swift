import Foundation
import HegelTesting
import Testing

@testable import FilesKit

@Suite("Ignore Tests")
struct IgnoreTests {
    @Test("Empty patterns don't ignore anything")
    func testEmptyPatterns() {
        let patterns = Ignore()

        #expect(!patterns.shouldIgnore("file.txt"))
        #expect(!patterns.shouldIgnore("dir/file.txt"))
        #expect(!patterns.shouldIgnore(".hidden"))
    }

    @Test("Simple filename pattern")
    func testSimpleFilename() {
        let patterns = Ignore(patterns: ["*.log"])

        #expect(patterns.shouldIgnore("error.log"))
        #expect(patterns.shouldIgnore("debug.log"))
        #expect(!patterns.shouldIgnore("error.txt"))
        #expect(patterns.shouldIgnore("dir/error.log"))
    }

    @Test("Directory-specific pattern")
    func testDirectoryPattern() {
        let patterns = Ignore(patterns: ["node_modules/"])

        #expect(patterns.shouldIgnore("node_modules", isDirectory: true))
        #expect(!patterns.shouldIgnore("node_modules", isDirectory: false))
        #expect(!patterns.shouldIgnore("node_modules.txt"))
    }

    @Test("Wildcard patterns")
    func testWildcardPatterns() {
        let patterns = Ignore(patterns: ["*.tmp", "temp*"])

        #expect(patterns.shouldIgnore("file.tmp"))
        #expect(patterns.shouldIgnore("tempfile"))
        #expect(patterns.shouldIgnore("temporary"))
        #expect(!patterns.shouldIgnore("file.txt"))
    }

    @Test("Nested directory patterns")
    func testNestedPatterns() {
        let patterns = Ignore(patterns: ["build/**/*.o"])

        #expect(patterns.shouldIgnore("build/main.o"))
        #expect(patterns.shouldIgnore("build/src/main.o"))
        #expect(patterns.shouldIgnore("build/src/lib/helper.o"))
        #expect(!patterns.shouldIgnore("src/main.o"))
    }

    @Test("Root-relative patterns")
    func testRootRelativePatterns() {
        let patterns = Ignore(patterns: ["/config.txt"])

        #expect(patterns.shouldIgnore("config.txt"))
        #expect(!patterns.shouldIgnore("dir/config.txt"))
    }

    @Test("Negation patterns")
    func testNegationPatterns() {
        let patterns = Ignore(patterns: [
            "*.log",
            "!important.log",
        ])

        #expect(patterns.shouldIgnore("error.log"))
        #expect(patterns.shouldIgnore("debug.log"))
        #expect(!patterns.shouldIgnore("important.log"))
    }

    @Test("Comment and empty lines are ignored")
    func testCommentsAndEmptyLines() {
        let patterns = Ignore(patterns: [
            "# This is a comment",
            "",
            "*.log",
            "  ",
            "# Another comment",
        ])

        #expect(patterns.shouldIgnore("error.log"))
        #expect(!patterns.shouldIgnore("# This is a comment"))
    }

    @Test("Hidden files pattern")
    func testHiddenFiles() {
        let patterns = Ignore(patterns: [".*"])

        #expect(patterns.shouldIgnore(".hidden"))
        #expect(patterns.shouldIgnore(".git"))
        #expect(patterns.shouldIgnore("dir/.hidden"))
        #expect(!patterns.shouldIgnore("visible.txt"))
    }

    @Test("Multiple patterns with priority")
    func testMultiplePatternsWithPriority() {
        let patterns = Ignore(patterns: [
            "*.txt",
            "!important.txt",
            "*.txt",  // This should re-ignore important.txt
        ])

        #expect(patterns.shouldIgnore("file.txt"))
        #expect(patterns.shouldIgnore("important.txt"))  // Last matching pattern wins
    }

    @Test("Complex real-world patterns")
    func testRealWorldPatterns() {
        let patterns = Ignore(patterns: [
            "node_modules/",
            ".git/",
            "*.log",
            "*.tmp",
            "build/",
            ".DS_Store",
            "thumbs.db",
        ])

        #expect(patterns.shouldIgnore("node_modules", isDirectory: true))
        #expect(patterns.shouldIgnore(".git", isDirectory: true))
        #expect(patterns.shouldIgnore("error.log"))
        #expect(patterns.shouldIgnore("temp.tmp"))
        #expect(patterns.shouldIgnore("build", isDirectory: true))
        #expect(patterns.shouldIgnore(".DS_Store"))
        #expect(patterns.shouldIgnore("thumbs.db"))
        #expect(!patterns.shouldIgnore("src/main.swift"))
    }

    @Test("Specific file extension in directory")
    func testSpecificExtensionInDirectory() {
        let patterns = Ignore(patterns: ["*.class"])

        #expect(patterns.shouldIgnore("Main.class"))
        #expect(patterns.shouldIgnore("com/example/Main.class"))
        #expect(!patterns.shouldIgnore("Main.java"))
    }

    @Test("Question mark wildcard")
    func testQuestionMarkWildcard() {
        let patterns = Ignore(patterns: ["file?.txt"])

        #expect(patterns.shouldIgnore("file1.txt"))
        #expect(patterns.shouldIgnore("filea.txt"))
        #expect(!patterns.shouldIgnore("file.txt"))
        #expect(!patterns.shouldIgnore("file12.txt"))
    }

    @Test(".filesignore and .files are always ignored by default")
    func testFilesignoreIgnoredByDefault() {
        // Even with empty patterns, .filesignore and .files should be ignored
        let emptyPatterns = Ignore(patterns: [])
        #expect(emptyPatterns.shouldIgnore(".filesignore"))
        #expect(emptyPatterns.shouldIgnore(".files"))

        // With other patterns, .filesignore and .files should still be ignored
        let withPatterns = Ignore(patterns: ["*.log", "*.tmp"])
        #expect(withPatterns.shouldIgnore(".filesignore"))
        #expect(withPatterns.shouldIgnore(".files"))

        // In subdirectories should also be ignored
        #expect(withPatterns.shouldIgnore("subdir/.filesignore"))
        #expect(withPatterns.shouldIgnore("path/to/.filesignore"))
        #expect(withPatterns.shouldIgnore("subdir/.files"))
        #expect(withPatterns.shouldIgnore("path/to/.files"))

        // But other files starting with .files should not be ignored
        #expect(!withPatterns.shouldIgnore(".filesignore.backup"))
    }

    @Test("No negation includes .filesignore or .files again")
    func testFilesignoreCannotBeIncluded() {
        // A source folder's .filesignore could otherwise sync its .files into the destination
        let patterns = Ignore(patterns: ["!.filesignore", "!.files"])

        #expect(patterns.shouldIgnore(".filesignore"))
        #expect(patterns.shouldIgnore(".files"))
    }

    @Test("Text a pattern needs is found wherever its wildcards and escapes put it")
    func testRequiredText() {
        // "**/" also matches no directories, so its slash is not required
        let nested = Ignore(patterns: ["build/**/*.txt"])
        #expect(nested.shouldIgnore("build/notes.txt"))
        #expect(nested.shouldIgnore("app/build/a/b/notes.txt"))
        #expect(!nested.shouldIgnore("build.txt"))

        let escaped = Ignore(patterns: ["\\*.bak", "a\\?b"])
        #expect(escaped.shouldIgnore("dir/*.bak"))
        #expect(!escaped.shouldIgnore("file.bak"))
        #expect(escaped.shouldIgnore("a?b"))
        #expect(!escaped.shouldIgnore("axb"))

        let rooted = Ignore(patterns: ["/out?/*.o"])
        #expect(rooted.shouldIgnore("out1/main.o"))
        #expect(!rooted.shouldIgnore("src/out1/main.o"))

        // Only wildcards: every path has to be matched
        let wildcards = Ignore(patterns: ["*", "!**"])
        #expect(!wildcards.shouldIgnore("any/path.txt"))
    }

    @Test("A pattern ending in a backslash escapes nothing")
    func testTrailingBackslash() {
        let patterns = Ignore(patterns: ["temp\\"])
        #expect(patterns.shouldIgnore("temp"))
        #expect(!patterns.shouldIgnore("temp2"))
    }
}

// MARK: - Properties

/// `Ignore` against a reference matcher written from the pattern syntax it supports: `*` and
/// `?` stay inside one path component, `**/` spans folders, a trailing `**` matches
/// everything, a leading `/` anchors at the root, a trailing `/` matches folders only, `!`
/// re-includes, `\\` escapes, and the last matching pattern decides. The reference treats every
/// character of a file name alike, line breaks included.
@Suite("Ignore properties", .hegel)
struct IgnoreProperties {
    /// Patterns made of the syntax characters and two letters, so wildcards, escapes and
    /// anchors meet paths built from the same letters
    static let pattern: Gen<String> = .oneOf(
        .string(of: .characters("ab./*?\\"), count: 0...7),
        Hegel.zip(
            Gen.element(of: ["", "!", "/", "!/", " ", "#"]),
            Gen.string(of: .characters("ab.*?\\/"), count: 1...6),
            Gen.element(of: ["", "/", " "])
        )
        .map { $0 + $1 + $2 },
        .string(of: .characters("ab./*?\\!# "), count: 0...8)
    )

    /// Relative paths whose names use the same letters, and sometimes a line break, an
    /// asterisk, a space, a backslash or an accent
    static let path: Gen<String> = Gen.array(
        of: .oneOf(
            .string(of: .characters("ab."), count: 1...3),
            .string(of: .characters("ab.*?\\ \ne\u{301}é"), count: 1...3)
        ),
        count: 1...4
    )
    .map { $0.joined(separator: "/") }

    /// `.files`, `.filesignore` and leftover temporary files are ignored in any folder,
    /// whatever patterns come after them, negations included.
    @Test(.hegel(testCases: 1_000))
    func noPatternIncludesTheToolsOwnFiles() throws {
        // `!.files` in a source's .filesignore once synced its .files into the destination
        try property(
            examples: [["patterns": ["!.files"], "folders": [String](), "name": ".files", "isDirectory": false]],
            reaching: ["with a negation"]
        ) { tc in
            let patterns = try tc.draw(
                .array(
                    of: .oneOf(
                        .element(of: ["!.files", "!.filesignore", "!*", "!**", "!.*", "!*.files-tmp*", "!**/.files", "!/.files"]),
                        Self.pattern),
                    count: 0...4),
                named: "patterns")
            let folders = try tc.draw(.array(of: .element(of: ["a", "b.c", ".files-dir"]), count: 0...2), named: "folders")
            let name = try tc.draw(
                .oneOf(
                    .element(of: [".files", ".filesignore"]),
                    Gen.string(of: .characters("ab."), count: 0...4).map { ".\($0).files-tmp" },
                    Hegel.zip(Gen.string(of: .characters("ab"), count: 0...3), .element(of: [".flac", ".a.b", "."]))
                        .map { ".\($0)AAAA.files-tmp\($1)" }),
                named: "name")
            let isDirectory = try tc.draw(.bool(probability: 0.2), named: "isDirectory")
            let path = (folders + [name]).joined(separator: "/")

            #expect(Ignore(patterns: patterns).shouldIgnore(path, isDirectory: isDirectory), "\(path.debugDescription)")
            if patterns.contains(where: { $0.hasPrefix("!") }) { try tc.event("with a negation") }
        }
    }

    /// Whether a path is ignored is what the reference matcher says, for files and folders.
    @Test(.hegel(testCases: 2_000))
    func ignoringMatchesTheReference() throws {
        try property(
            // A name that ends in a line break once matched the pattern for the name without it
            examples: [["patterns": ["?"], "path": "?\n", "isDirectory": false]],
            reaching: ["ignored", "re-included", "kept"]
        ) { tc in
            let patterns = try tc.draw(.array(of: Self.pattern, count: 0...4), named: "patterns")
            let path = try tc.draw(Self.path, named: "path")
            let isDirectory = try tc.draw(.bool(), named: "isDirectory")

            let expected = Reference(patterns: patterns).ignores(path, isDirectory: isDirectory)
            #expect(
                Ignore(patterns: patterns).shouldIgnore(path, isDirectory: isDirectory)
                    == (expected == true))

            switch expected {
                case .some(true): try tc.event("ignored")
                case .some(false): try tc.event("re-included")
                case .none: try tc.event("kept")
            }
        }
    }

    /// A name with every character escaped is matched literally: it ignores exactly the paths
    /// that have a component equal to the name, whatever characters the name holds.
    @Test(.hegel(testCases: 1_000))
    func anEscapedNameMatchesItselfLiterally() throws {
        try property(reaching: ["has the name", "lacks the name"]) { tc in
            let name = try tc.draw(Self.literalName, named: "name")
            let components = try tc.draw(
                .array(of: .oneOf(.just(name), Self.literalName), count: 1...3),
                named: "components")
            let path = components.joined(separator: "/")

            let escaped = name.map { "\\\($0)" }.joined()
            let ignored = Ignore(patterns: [escaped]).shouldIgnore(path)
            let expected = components.contains { Array($0.unicodeScalars) == Array(name.unicodeScalars) }
            #expect(ignored == expected)
            try tc.event(expected ? "has the name" : "lacks the name")
        }
    }

    /// Any text but a slash, and no edge whitespace, which pattern lines lose to trimming
    static let literalName: Gen<String> = Gen.oneOf(
        Gen.string(of: .characters("ab.*?[]()+^$|{}\\"), count: 1...4),
        Gen.string(count: 1...6)
    )
    .map { $0.replacing("/", with: "_") }
    .filter { name in
        // A backslash and a character that extends the one before it, such as a combining
        // accent, are one `Character`, which the pattern parser does not see as an escape
        name.allSatisfy { "\\\($0)".count == 2 }
            && name.unicodeScalars.first.map { !Self.isTrimmed($0) } == true
            && name.unicodeScalars.last.map { !Self.isTrimmed($0) } == true
    }

    static func isTrimmed(_ scalar: Unicode.Scalar) -> Bool {
        CharacterSet.whitespaces.contains(scalar)
    }

    /// The pattern syntax, matched by backtracking over Unicode scalars
    /// A temporary file a copy builds next to its destination is ignored, as `.files` is,
    /// so one an interrupted run leaves is never compared or synced, whatever its folder
    /// and however long the destination's name.
    @Test(.hegel(testCases: 500))
    func temporaryFilesAreIgnored() throws {
        try property { tc in
            let folder = try tc.draw(.element(of: ["", "a/", "a/b/"]), named: "folder")
            let name = try tc.draw(
                .oneOf(Gen.string(of: .characters("ab.-"), count: 1...8), .string(count: 1...250)), named: "name")
            let pathExtension = try tc.draw(.element(of: ["", ".flac", ".mkv", ".a.b", "." + String(repeating: "x", count: 240)]), named: "extension")
            let destination = "/tmp/\(folder)\(name.replacing("/", with: "_"))\(pathExtension)"
            let withTemporaryFile = temporaryFile(nextTo: destination)
            let temporary = try withTemporaryFile { Result<String, FileSystemError>.success($0) }.get()
            let relative = folder + (temporary as NSString).lastPathComponent

            #expect(Ignore(patterns: []).shouldIgnore(relative), "\(relative)")
        }
    }

    /// A `.filesignore` as written: its lines, line ending and byte order mark
    static let ignoreFile = Gen.optional(
        Hegel.zip(
            Gen.array(of: Self.pattern, count: 0...4), Gen.element(of: ["\n", "\r\n", "\r"]),
            Gen.bool(probability: 0.2)))

    /// Loading reads the home `.filesignore`, then the left one, then the right one, each line
    /// a pattern, so a later file can re-include what an earlier one ignores. It lists the
    /// files it read, in that order.
    @Test(.hegel(testCases: 300))
    func loadingAppliesEachFileInOrder() async throws {
        try await property(reaching: ["both files", "byte order mark", "ignored"]) { tc in
            let left = try tc.draw(Self.ignoreFile, named: "left")
            let right = try tc.draw(Self.ignoreFile, named: "right")
            let paths = try tc.draw(.array(of: Self.path, count: 1...6), named: "paths")
            let isDirectory = try tc.draw(.bool(), named: "isDirectory")
            let leftDirectory = try TestHelpers.createTestDirectory(files: [:])
            let rightDirectory = try TestHelpers.createTestDirectory(files: [:])
            defer {
                try? TestHelpers.cleanupTestDirectory(leftDirectory)
                try? TestHelpers.cleanupTestDirectory(rightDirectory)
            }
            var loaded: [String] = []
            let home = URL.homeDirectory.appending(path: ".filesignore").path(percentEncoded: false)
            let homeLines = (try? String(contentsOfFile: home, encoding: .utf8))?.components(separatedBy: .newlines)
            if homeLines != nil { loaded.append(home) }
            for (file, directory) in [(left, leftDirectory), (right, rightDirectory)] {
                if let (lines, lineEnding, byteOrderMark) = file {
                    let url = URL(fileURLWithPath: directory.path(percentEncoded: false)).appendingPathComponent(".filesignore")
                    try Data(((byteOrderMark ? "\u{FEFF}" : "") + lines.joined(separator: lineEnding)).utf8).write(to: url)
                    loaded.append(url.path(percentEncoded: false))
                }
            }

            let ignore = await Ignore.load(
                leftPath: leftDirectory.path(percentEncoded: false), rightPath: rightDirectory.path(percentEncoded: false))
            let expected = Ignore(patterns: (homeLines ?? []) + (left?.0 ?? []) + (right?.0 ?? []))

            for path in paths {
                #expect(
                    ignore.shouldIgnore(path, isDirectory: isDirectory) == expected.shouldIgnore(path, isDirectory: isDirectory),
                    "\(path.debugDescription)")
                if expected.shouldIgnore(path, isDirectory: isDirectory) { try tc.event("ignored") }
            }
            #expect(ignore.loadedFiles == loaded)
            if left != nil && right != nil { try tc.event("both files") }
            if left?.2 == true || right?.2 == true { try tc.event("byte order mark") }
        }
    }

    struct Reference {
        enum Token: Equatable {
            case literal([Unicode.Scalar])
            /// `*`: anything within one component
            case star
            /// `?`: one character other than a slash
            case question
            /// `**/`: nothing, or anything that ends with a slash
            case folders
            /// A trailing `**`: anything
            case anything
        }

        struct Pattern {
            let isNegation: Bool
            let isDirectoryOnly: Bool
            let isRooted: Bool
            let tokens: [Token]
        }

        let patterns: [Pattern]
        /// Ignored whatever the patterns say
        let alwaysIgnored: [Pattern]

        init(patterns lines: [String]) {
            patterns = lines.compactMap(Self.pattern)
            alwaysIgnored = [".filesignore", ".files", "*.files-tmp", "*.files-tmp.*"].compactMap(Self.pattern)
        }

        static func pattern(_ line: String) -> Pattern? {
            var text = Substring(line.trimmingCharacters(in: .whitespaces))
            guard !text.isEmpty, !text.hasPrefix("#") else {
                return nil
            }
            let isNegation = text.hasPrefix("!")
            if isNegation { text = text.dropFirst() }
            let isDirectoryOnly = text.hasSuffix("/")
            if isDirectoryOnly { text = text.dropLast() }
            let isRooted = text.hasPrefix("/")
            if isRooted { text = text.dropFirst() }

            var tokens: [Token] = []
            let characters = Array(text)
            var i = 0
            while i < characters.count {
                switch characters[i] {
                    case "*" where i + 1 < characters.count && characters[i + 1] == "*":
                        if i + 2 < characters.count, characters[i + 2] == "/" {
                            tokens.append(.folders)
                            i += 3
                        } else if i + 2 == characters.count {
                            tokens.append(.anything)
                            i += 2
                        } else {
                            tokens.append(.star)
                            i += 1
                        }
                    case "*":
                        tokens.append(.star)
                        i += 1
                    case "?":
                        tokens.append(.question)
                        i += 1
                    case "\\":
                        if i + 1 < characters.count {
                            tokens.append(.literal(Array(characters[i + 1].unicodeScalars)))
                        }
                        i += 2
                    default:
                        tokens.append(.literal(Array(characters[i].unicodeScalars)))
                        i += 1
                }
            }
            return Pattern(
                isNegation: isNegation, isDirectoryOnly: isDirectoryOnly, isRooted: isRooted,
                tokens: tokens)
        }

        /// true when ignored, false when a negation re-included it, nil when no pattern matched
        func ignores(_ path: String, isDirectory: Bool) -> Bool? {
            let scalars = Array(path.unicodeScalars)
            if alwaysIgnored.contains(where: { matches($0, scalars, isDirectory: isDirectory) }) {
                return true
            }
            return patterns.last { matches($0, scalars, isDirectory: isDirectory) }
                .map { !$0.isNegation }
        }

        private func matches(_ pattern: Pattern, _ path: [Unicode.Scalar], isDirectory: Bool) -> Bool {
            if pattern.isDirectoryOnly && !isDirectory {
                return false
            }
            let starts = pattern.isRooted ? [0] : [0] + path.indices.filter { path[$0] == "/" }.map { $0 + 1 }
            return starts.contains { start in
                Self.match(pattern.tokens[...], path, start).contains { end in
                    end == path.count || path[end] == "/"
                }
            }
        }

        /// Every end position the tokens can reach from `start`
        private static func match(_ tokens: ArraySlice<Token>, _ path: [Unicode.Scalar], _ start: Int) -> Set<Int> {
            guard let token = tokens.first else {
                return [start]
            }
            let rest = tokens.dropFirst()
            let ends: [Int]
            switch token {
                case .literal(let scalars):
                    ends =
                        start + scalars.count <= path.count
                            && Array(path[start..<start + scalars.count]) == scalars
                        ? [start + scalars.count] : []
                case .question:
                    ends = start < path.count && path[start] != "/" ? [start + 1] : []
                case .star:
                    let stop = path[start...].firstIndex(of: "/") ?? path.count
                    ends = Array(start...stop)
                case .folders:
                    ends = [start] + (start..<path.count).filter { path[$0] == "/" }.map { $0 + 1 }
                case .anything:
                    ends = Array(start...path.count)
            }
            return ends.reduce(into: Set<Int>()) { $0.formUnion(match(rest, path, $1)) }
        }
    }
}
