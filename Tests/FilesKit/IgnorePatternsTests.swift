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
        #expect(nested.shouldIgnore("build/a/b/notes.txt"))
        #expect(!nested.shouldIgnore("app/build/a/b/notes.txt"))
        #expect(Ignore(patterns: ["**/build/*.txt"]).shouldIgnore("app/build/notes.txt"))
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
/// re-includes, `\\` escapes the next Unicode scalar, whitespace at the ends of a line is
/// trimmed unless escaped, and the last matching pattern decides. The reference reads
/// patterns and paths as Unicode scalars, as the file system names files, line breaks
/// included.
@Suite("Ignore properties", .hegel)
struct IgnoreProperties {
    /// Patterns made of the syntax characters and two letters, so wildcards, escapes and
    /// anchors meet paths built from the same letters. There are also patterns with other
    /// letters, digits and regular-expression characters, and any text.
    static let pattern: Gen<String> = Hegel.zip(
        Gen.element(of: ["", "", "!"]),
        .oneOf(
            .string(of: .characters("ab./*?\\"), count: 0...7),
            Hegel.zip(
                Gen.element(of: ["", "!", "/", "!/", " ", "#", "\\ ", "\\#", "\\!"]),
                Gen.string(of: .characters("ab.*?\\/\u{301}"), count: 1...6),
                Gen.element(of: ["", "/", " ", "\\ ", "\\\\ ", "\\\t ", "\\"])
            )
            .map { $0 + $1 + $2 },
            .string(of: .characters("ab./*?\\!# "), count: 0...8),
            .string(of: .characters("aAb1-_()[]{}+^$|é*?/\\"), count: 1...6),
            .string(count: 0...8)
        )
    )
    .map { $0 + $1 }

    /// Relative paths whose names use the same letters, and sometimes a line break, an
    /// asterisk, a space, a backslash, an accent, a capital, a digit or a
    /// regular-expression character
    static let path: Gen<String> = Gen.array(
        of: .oneOf(
            .string(of: .characters("ab."), count: 1...3),
            .string(of: .characters("ab.*?\\ \ne\u{301}é"), count: 1...3),
            .string(of: .characters("aAb1-_()[]{}+^$|é"), count: 1...3)
        ),
        count: 1...4
    )
    .map { $0.joined(separator: "/") }

    /// Each name drawn, as it is or with each of its letters drawn in either case
    static func inAnyCase(_ names: Gen<String>) -> Gen<String> {
        Gen { tc in
            let name = try tc.draw(names)
            if try tc.draw(.bool(probability: 0.3)) {
                return name
            }
            var spelled = ""
            for character in name {
                spelled += try tc.draw(.bool()) ? character.uppercased() : String(character)
            }
            return spelled
        }
    }

    /// Whether a path component is one of the tool's own files, whatever its case:
    /// `.files`, `.filesignore`, or a temporary file a copy builds
    static func isOwnFile(_ component: String) -> Bool {
        let name = component.lowercased()
        return name == ".files" || name == ".filesignore" || name.hasSuffix(".files-tmp")
            || name.contains(".files-tmp.")
    }

    /// `.files`, `.filesignore` and leftover temporary files are ignored in any folder,
    /// whatever patterns come after them, negations included.
    @Test(.hegel(testCases: 1_000))
    func noPatternIncludesTheToolsOwnFiles() throws {
        // `!.files` in a source's .filesignore once synced its .files into the destination
        try property(
            examples: [
                [
                    "patterns": ["!.files"], "folders": [String](), "name": ".files",
                    "isDirectory": false,
                ],
                // On a case-insensitive volume the next run reads `.Files` as the destination's
                // settings, so a source's `.Files` with `deletions = true` once synced into it
                [
                    "patterns": [String](), "folders": [String](), "name": ".Files",
                    "isDirectory": false,
                ],
            ],
            reaching: ["with a negation", "spelled with a capital"]
        ) { tc in
            let patterns = try tc.draw(
                .array(
                    of: .oneOf(
                        .element(of: [
                            "!.files", "!.filesignore", "!*", "!**", "!.*", "!*.files-tmp*",
                            "!**/.files", "!/.files",
                        ]),
                        Self.pattern),
                    count: 0...4),
                named: "patterns")
            let folders = try tc.draw(
                .array(of: .element(of: ["a", "b.c", ".files-dir"]), count: 0...2), named: "folders"
            )
            let name = try tc.draw(
                Self.inAnyCase(
                    .oneOf(
                        .element(of: [".files", ".filesignore"]),
                        Gen.string(of: .characters("ab."), count: 0...4).map { ".\($0).files-tmp" },
                        Hegel.zip(
                            Gen.string(of: .characters("ab"), count: 0...3),
                            .element(of: [".flac", ".a.b", "."])
                        )
                        .map { ".\($0)AAAA.files-tmp\($1)" })),
                named: "name")
            let isDirectory = try tc.draw(.bool(probability: 0.2), named: "isDirectory")
            let path = (folders + [name]).joined(separator: "/")

            #expect(
                Ignore(patterns: patterns).shouldIgnore(path, isDirectory: isDirectory),
                "\(path.debugDescription)")
            if patterns.contains(where: { $0.hasPrefix("!") }) { try tc.event("with a negation") }
            // The tool's own name, not the filler around it
            if let own = name.range(of: ".files", options: .caseInsensitive), name[own] != ".files"
            {
                try tc.event("spelled with a capital")
            }
        }
    }

    /// With no patterns, only the tool's own files are ignored: a name that resembles one,
    /// such as `.files.bak`, `x.files` or `.files-tmpl`, is kept, in any folder.
    @Test(.hegel(testCases: 1_000))
    func namesLikeTheToolsOwnFilesAreKept() throws {
        try property(
            examples: [["folders": [String](), "name": ".files.bak", "isDirectory": false]],
            reaching: ["kept", "ignored"]
        ) { tc in
            let folders = try tc.draw(
                .array(of: .element(of: ["a", ".files-dir", ".filesx"]), count: 0...2),
                named: "folders")
            let name = try tc.draw(
                Self.inAnyCase(
                    .oneOf(
                        // One edit away from an own name
                        Hegel.zip(
                            Gen.element(of: [
                                ".files", ".filesignore", ".a.files-tmp", ".a.files-tmp.flac",
                            ]),
                            Gen.int(in: 0...20), Gen.element(of: ["", "x", ".", "-", " ", "/"])
                        )
                        .map { name, position, insert in
                            var characters = Array(name)
                            let index = position % (characters.count + 1)
                            if insert.isEmpty {
                                characters.remove(at: min(index, characters.count - 1))
                            } else if insert == "/" {
                                characters.insert(contentsOf: "x", at: index)
                            } else {
                                characters.insert(contentsOf: insert, at: index)
                            }
                            return String(characters)
                        },
                        .element(of: [
                            ".files.bak", ".filesrc", "x.files", ".files-tmpl", "files", ".file",
                            ".files-tmp-x",
                        ]),
                        Gen.string(of: .characters(".filesgnortmp-x"), count: 1...12))),
                named: "name")
            let isDirectory = try tc.draw(.bool(probability: 0.2), named: "isDirectory")
            let path = (folders + [name]).joined(separator: "/")
            let expected = (folders + [name]).contains(where: Self.isOwnFile)

            #expect(
                Ignore(patterns: []).shouldIgnore(path, isDirectory: isDirectory) == expected,
                "\(path.debugDescription)")
            try tc.event(expected ? "ignored" : "kept")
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
        try property(
            examples: [
                // The backslash and the accent were one `Character`, so the parser missed the
                // escape and looked for the backslash
                ["name": "\u{301}", "components": ["\u{301}"]],
                // Trimming took the escaped space, so no pattern could ignore "a "
                ["name": "a ", "components": ["a "]],
            ],
            reaching: [
                "has the name", "lacks the name", "starts with a mark the backslash joins",
                "ends with whitespace",
            ]
        ) { tc in
            let name = try tc.draw(Self.literalName, named: "name")
            let components = try tc.draw(
                .array(of: .oneOf(.just(name), Self.literalName), count: 1...3),
                named: "components")
            let path = components.joined(separator: "/")

            let escaped = name.unicodeScalars.map { "\\" + String($0) }.joined()
            let ignored = Ignore(patterns: [escaped]).shouldIgnore(path)
            let expected = components.contains {
                Array($0.unicodeScalars) == Array(name.unicodeScalars)
            }
            #expect(ignored == expected)
            try tc.event(expected ? "has the name" : "lacks the name")
            if let first = name.unicodeScalars.first, "\\\(first)".count == 1 {
                try tc.event("starts with a mark the backslash joins")
            }
            if let last = name.unicodeScalars.last, CharacterSet.whitespaces.contains(last) {
                try tc.event("ends with whitespace")
            }
        }
    }

    /// Any text but a slash scalar, which separates path components. Names can start with a
    /// mark that joins the backslash before it into one `Character`, and start or end with
    /// whitespace, which an escape keeps.
    static let literalName: Gen<String> = Gen.oneOf(
        Gen.string(of: .characters("ab.*?[]()+^$|{}\\"), count: 1...4),
        Gen.string(of: .characters("a \t\u{301}\u{200D}\u{0D4E}"), count: 1...4),
        Gen.string(count: 1...6)
    )
    .map { String(String.UnicodeScalarView($0.unicodeScalars.map { $0 == "/" ? "_" : $0 })) }

    /// The pattern syntax, matched by backtracking over Unicode scalars
    /// A temporary file a copy builds next to its destination is ignored, as `.files` is,
    /// so one an interrupted run leaves is never compared or synced, whatever its folder
    /// and however long the destination's name.
    @Test(.hegel(testCases: 500))
    func temporaryFilesAreIgnored() throws {
        try property { tc in
            let folder = try tc.draw(.element(of: ["", "a/", "a/b/"]), named: "folder")
            let name = try tc.draw(
                .oneOf(Gen.string(of: .characters("ab.-"), count: 1...8), .string(count: 1...250)),
                named: "name")
            let pathExtension = try tc.draw(
                .element(of: [
                    "", ".flac", ".mkv", ".a.b", "." + String(repeating: "x", count: 240),
                ]), named: "extension")
            let destination = "/tmp/\(folder)\(name.replacing("/", with: "_"))\(pathExtension)"
            let withTemporaryFile = temporaryFile(nextTo: destination)
            let temporary = try withTemporaryFile { Result<String, FileSystemError>.success($0) }
                .get()
            let relative = folder + (temporary as NSString).lastPathComponent

            #expect(Ignore(patterns: []).shouldIgnore(relative), "\(relative)")
        }
    }

    /// A `.filesignore` as written: absent, not UTF-8, or its lines, line ending and byte order
    /// mark
    enum IgnoreFile: Sendable, CustomStringConvertible {
        case absent
        case unreadable
        case text(lines: [String], lineEnding: String, byteOrderMark: Bool)

        var lines: [String] {
            if case .text(let lines, _, _) = self { lines } else { [] }
        }

        var description: String {
            switch self {
                case .absent: "absent"
                case .unreadable: "unreadable"
                case .text(let lines, let lineEnding, let byteOrderMark):
                    ((byteOrderMark ? "\u{FEFF}" : "") + lines.joined(separator: lineEnding))
                        .debugDescription
            }
        }
    }

    /// A pattern as a line of a file holds it, since a line break would end the line, and
    /// short patterns that the paths often meet, so one file can undo another
    static let line: Gen<String> = .oneOf(
        Self.pattern.map { pattern in
            String(
                String.UnicodeScalarView(
                    pattern.unicodeScalars.map { CharacterSet.newlines.contains($0) ? "_" : $0 }))
        },
        .element(of: ["a", "!a", "b", "!b", "*", "!*", "a*", "!a*", "**/b", "!**/b", "*.", "!*."])
    )

    static let ignoreFile: Gen<IgnoreFile> = .oneOf(
        .element(of: [.absent, .unreadable]),
        Hegel.zip(
            Gen.array(of: Self.line, count: 0...4), Gen.element(of: ["\n", "\r\n", "\r"]),
            Gen.bool(probability: 0.2)
        )
        .map { IgnoreFile.text(lines: $0, lineEnding: $1, byteOrderMark: $2) }
    )

    /// A file with each of the other's lines negated, or a negation's `!` taken off
    static func turnedAround(_ file: IgnoreFile) -> IgnoreFile {
        guard case .text(let lines, let lineEnding, _) = file else {
            return .absent
        }
        let turned = lines.map { $0.hasPrefix("!") ? String($0.dropFirst()) : "!" + $0 }
        return .text(lines: turned, lineEnding: lineEnding, byteOrderMark: false)
    }

    /// Loading reads the home `.filesignore`, then the left one, then the right one, each line
    /// a pattern, so a later file can re-include what an earlier one ignores. It lists the
    /// files it read, in that order, and skips a file that is not text.
    @Test(.hegel(testCases: 300))
    func loadingAppliesEachFileInOrder() async throws {
        try await property(reaching: [
            "every file", "byte order mark", "ignored", "skipped a file",
            "order of the sides decided", "order of home and left decided",
        ]) { tc in
            let left = try tc.draw(Self.ignoreFile, named: "left")
            // Sometimes another file turns each of the left's lines around, so which file comes
            // first decides. The right decides last, so home counts only if the right says
            // nothing.
            let turned = Gen.just(Self.turnedAround(left))
            let home = try tc.draw(.oneOf(Self.ignoreFile, turned), named: "home")
            let right = try tc.draw(
                .oneOf(Self.ignoreFile, turned, .just(.absent)), named: "right")
            let paths = try tc.draw(
                .array(
                    of: .oneOf(Self.path, .element(of: ["a", "b", "a/b", "b/a", "ab", "a."])),
                    count: 1...6),
                named: "paths")
            let isDirectory = try tc.draw(.bool(), named: "isDirectory")
            let homeDirectory = try TestHelpers.createTestDirectory(files: [:])
            let leftDirectory = try TestHelpers.createTestDirectory(files: [:])
            let rightDirectory = try TestHelpers.createTestDirectory(files: [:])
            defer {
                try? TestHelpers.cleanupTestDirectory(homeDirectory)
                try? TestHelpers.cleanupTestDirectory(leftDirectory)
                try? TestHelpers.cleanupTestDirectory(rightDirectory)
            }
            var loaded: [String] = []
            for (file, directory) in [
                (home, homeDirectory), (left, leftDirectory), (right, rightDirectory),
            ] {
                let url = URL(fileURLWithPath: directory.path(percentEncoded: false))
                    .appendingPathComponent(".filesignore")
                switch file {
                    case .absent:
                        break
                    case .unreadable:
                        try Data([0x80, 0x81, 0xFE]).write(to: url)
                    case .text(let lines, let lineEnding, let byteOrderMark):
                        try Data(
                            ((byteOrderMark ? "\u{FEFF}" : "") + lines.joined(separator: lineEnding))
                                .utf8
                        ).write(to: url)
                        loaded.append(url.path(percentEncoded: false))
                }
            }

            let ignore = await Ignore.load(
                leftPath: leftDirectory.path(percentEncoded: false),
                rightPath: rightDirectory.path(percentEncoded: false), home: homeDirectory)
            let expected = Ignore(patterns: home.lines + left.lines + right.lines)
            let reordered = [
                Ignore(patterns: home.lines + right.lines + left.lines),
                Ignore(patterns: left.lines + home.lines + right.lines),
            ]
            let events = ["order of the sides decided", "order of home and left decided"]

            for path in paths {
                #expect(
                    ignore.shouldIgnore(path, isDirectory: isDirectory)
                        == expected.shouldIgnore(path, isDirectory: isDirectory),
                    "\(path.debugDescription)")
                if expected.shouldIgnore(path, isDirectory: isDirectory) { try tc.event("ignored") }
                for (other, event) in zip(reordered, events)
                where expected.shouldIgnore(path, isDirectory: isDirectory)
                    != other.shouldIgnore(path, isDirectory: isDirectory)
                {
                    try tc.event(event)
                }
            }
            #expect(ignore.loadedFiles == loaded)
            if case .text = home, case .text = left, case .text = right {
                try tc.event("every file")
            }
            for file in [home, left, right] {
                if case .text(_, _, true) = file { try tc.event("byte order mark") }
                if case .unreadable = file { try tc.event("skipped a file") }
            }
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
        /// Ignored whatever the patterns say, in any case
        let alwaysIgnored: [Pattern]

        init(patterns lines: [String]) {
            patterns = lines.compactMap(Self.pattern)
            alwaysIgnored = [".filesignore", ".files", "*.files-tmp", "*.files-tmp.*"].compactMap(
                Self.pattern)
        }

        static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
            CharacterSet.whitespaces.contains(scalar)
        }

        static func pattern(_ line: String) -> Pattern? {
            var text = Array(line.unicodeScalars)[...]
            // Whitespace at the start goes. At the end it goes unless an odd number of
            // backslashes come before it, which escape it.
            while let first = text.first, isBlank(first) { text = text.dropFirst() }
            while let last = text.last, isBlank(last),
                text.dropLast().reversed().prefix(while: { $0 == "\\" }).count % 2 == 0
            {
                text = text.dropLast()
            }
            guard let first = text.first, first != "#" else {
                return nil
            }
            let isNegation = first == "!"
            if isNegation { text = text.dropFirst() }
            let isDirectoryOnly = text.last == "/"
            if isDirectoryOnly { text = text.dropLast() }
            let isRooted = text.contains("/")
            if text.first == "/" { text = text.dropFirst() }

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
                            tokens.append(.literal([characters[i + 1]]))
                        }
                        i += 2
                    default:
                        tokens.append(.literal([characters[i]]))
                        i += 1
                }
            }
            return Pattern(
                isNegation: isNegation, isDirectoryOnly: isDirectoryOnly, isRooted: isRooted,
                tokens: tokens)
        }

        /// true when ignored, false when a negation re-included it, nil when no pattern matched
        ///
        /// A path in an ignored folder is ignored, and no negation changes that.
        func ignores(_ path: String, isDirectory: Bool) -> Bool? {
            let slashes = path.unicodeScalars.indices.filter { path.unicodeScalars[$0] == "/" }
            let isInIgnored = slashes.contains {
                ignoresItem(String(path.unicodeScalars[..<$0]), isDirectory: true) == true
            }
            return isInIgnored ? true : ignoresItem(path, isDirectory: isDirectory)
        }

        private func ignoresItem(_ path: String, isDirectory: Bool) -> Bool? {
            let scalars = Array(path.unicodeScalars)
            let folded = scalars.map(Self.fold)
            if alwaysIgnored.contains(where: {
                matches(Self.folded($0), folded, isDirectory: isDirectory)
            }) {
                return true
            }
            return patterns.last { matches($0, scalars, isDirectory: isDirectory) }
                .map { !$0.isNegation }
        }

        /// A scalar with its case folded away, where that gives one scalar
        static func fold(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
            let folded = String(scalar).folding(options: .caseInsensitive, locale: nil)
                .unicodeScalars
            return folded.count == 1 ? folded.first! : scalar
        }

        static func folded(_ pattern: Pattern) -> Pattern {
            Pattern(
                isNegation: pattern.isNegation, isDirectoryOnly: pattern.isDirectoryOnly,
                isRooted: pattern.isRooted,
                tokens: pattern.tokens.map { token in
                    if case .literal(let scalars) = token {
                        .literal(scalars.map(fold))
                    } else {
                        token
                    }
                })
        }

        private func matches(_ pattern: Pattern, _ path: [Unicode.Scalar], isDirectory: Bool)
            -> Bool
        {
            if pattern.isDirectoryOnly && !isDirectory {
                return false
            }
            let starts =
                pattern.isRooted
                ? [0] : [0] + path.indices.filter { path[$0] == "/" }.map { $0 + 1 }
            return starts.contains { start in
                Self.match(pattern.tokens[...], path, start).contains(path.count)
            }
        }

        /// Every end position the tokens can reach from `start`
        private static func match(
            _ tokens: ArraySlice<Token>, _ path: [Unicode.Scalar], _ start: Int
        ) -> Set<Int> {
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
