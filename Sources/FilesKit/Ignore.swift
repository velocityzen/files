import Foundation

/// Manages file ignore patterns similar to .gitignore
public struct Ignore: Sendable {
    private let patterns: [Pattern]
    /// Patterns no negation can undo, see `init(patterns:)`
    private let alwaysIgnored: [Pattern]

    /// Paths of .filesignore files that were successfully loaded
    public var loadedFiles: [String] = []

    /// Whether any ignore patterns were loaded from files
    public var hasLoadedFiles: Bool { !loadedFiles.isEmpty }

    private struct Pattern: Sendable {
        let original: String
        let isNegation: Bool
        let isDirectoryOnly: Bool
        /// Whether letters match in either case, see `init(patterns:)`
        let ignoresCase: Bool
        let regex: NSRegularExpression
        /// UTF-8 of plain text every path the pattern matches contains, see `translate(_:)`,
        /// lowercased when the pattern ignores case
        let requiredText: [UInt8]

        /// Reads a pattern line as Unicode scalars, the units a file name is made of. Every
        /// syntax character is one ASCII scalar, so a backslash escapes the next scalar even
        /// when that one, such as a combining accent, joins it into one `Character`.
        init?(line: String, ignoringCase: Bool = false) {
            var scalars = Array(line.unicodeScalars)[...]

            // Whitespace at the start goes. At the end it goes unless a backslash escapes
            // it, as in .gitignore, so `name\ ` matches a name that ends in a space.
            while let first = scalars.first, Self.isBlank(first) {
                scalars.removeFirst()
            }
            while let last = scalars.last, Self.isBlank(last), !Self.isEscaped(scalars.dropLast()) {
                scalars.removeLast()
            }

            // Skip empty lines and comments
            guard let first = scalars.first, first != "#" else {
                return nil
            }

            // Check for negation
            let isNegation = first == "!"
            if isNegation {
                scalars.removeFirst()
            }

            // Check if pattern is directory-only
            let isDirectoryOnly = scalars.last == "/"
            if isDirectoryOnly {
                scalars.removeLast()
            }

            self.original = line
            self.isNegation = isNegation
            self.isDirectoryOnly = isDirectoryOnly
            self.ignoresCase = ignoringCase

            // Convert glob pattern to regex
            let (regexPattern, requiredText) = Self.translate(Array(scalars))
            // A file name can hold line breaks: `.` must match them too
            var options: NSRegularExpression.Options = [.dotMatchesLineSeparators]
            if ignoringCase {
                options.insert(.caseInsensitive)
            }
            guard let regex = try? NSRegularExpression(pattern: regexPattern, options: options)
            else {
                return nil
            }

            self.regex = regex
            self.requiredText = Array(requiredText.utf8).map {
                ignoringCase ? Ignore.asciiLowercased($0) : $0
            }
        }

        private static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
            CharacterSet.whitespaces.contains(scalar)
        }

        /// Whether the scalar after `scalars` is escaped: an odd number of backslashes end them
        private static func isEscaped(_ scalars: ArraySlice<Unicode.Scalar>) -> Bool {
            scalars.reversed().prefix { $0 == "\\" }.count % 2 == 1
        }

        /// Converts a glob pattern to a regular expression pattern, and finds the longest run
        /// of plain text between its wildcards, which every path the pattern matches contains
        private static func translate(_ glob: [Unicode.Scalar]) -> (
            regex: String, requiredText: String
        ) {
            var pattern = ""
            var runs = [""]
            var i = 0

            // A literal scalar, as the regular expression matches it
            func appendLiteral(_ scalar: Unicode.Scalar) {
                if scalar.isASCII
                    && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
                    || scalar == "/" || scalar == "-" || scalar == "_"
                {
                    pattern.unicodeScalars.append(scalar)
                } else {
                    pattern += NSRegularExpression.escapedPattern(for: String(scalar))
                }
                runs[runs.count - 1].unicodeScalars.append(scalar)
            }

            // If pattern starts with /, it's relative to root
            let isRooted = glob.first == "/"
            if isRooted {
                i = 1
                pattern = "^"
            }

            while i < glob.count {
                switch glob[i] {
                    case "*":
                        runs.append("")
                        // Check for ** (matches any number of directories)
                        if i + 1 < glob.count && glob[i + 1] == "*" {
                            // ** followed by / or at the end
                            if i + 2 < glob.count && glob[i + 2] == "/" {
                                // **/ matches zero or more directories
                                pattern += "(.*/|)"
                                i += 2
                            } else if i + 2 >= glob.count {
                                // ** at the end matches everything
                                pattern += ".*"
                                i += 1
                            } else {
                                // ** not followed by /, treat as *
                                pattern += "[^/]*"
                            }
                        } else {
                            // Single * matches anything except /
                            pattern += "[^/]*"
                        }

                    case "?":
                        pattern += "[^/]"
                        runs.append("")

                    case "\\":
                        // Escape character; a trailing one escapes nothing
                        guard i + 1 < glob.count else {
                            break
                        }
                        i += 1
                        appendLiteral(glob[i])

                    default:
                        appendLiteral(glob[i])
                }

                i += 1
            }

            // If pattern doesn't start with ^, it can match anywhere in the path
            if !isRooted {
                pattern = "(^|/)" + pattern
            }

            // Pattern can match at the end or before a /. `\z` rather than `$`, which also
            // matches before a line break that ends the path.
            pattern += "(\\z|/)"

            return (pattern, runs.max { $0.utf8.count < $1.utf8.count } ?? "")
        }

        func matches(_ path: String, isDirectory: Bool) -> Bool {
            // If pattern is directory-only and path is not a directory, skip
            if isDirectoryOnly && !isDirectory {
                return false
            }

            // Most paths lack the pattern's plain text, which is far cheaper to look for than
            // running the regular expression. Both compare code points exactly, or ASCII
            // letters in either case. Outside ASCII, case folding can turn other letters
            // into these, so only the regular expression decides.
            if !requiredText.isEmpty,
                path.utf8.withContiguousStorageIfAvailable({ buffer in
                    ignoresCase
                        ? buffer.contains { $0 >= 0x80 }
                            || buffer.containsIgnoringASCIICase(bytes: requiredText)
                        : buffer.contains(bytes: requiredText)
                }) == false
            {
                return false
            }

            let range = NSRange(location: 0, length: path.utf16.count)
            return regex.firstMatch(in: path, options: [], range: range) != nil
        }
    }

    /// Creates an Ignore instance that ignores nothing
    public init() {
        self.patterns = []
        self.alwaysIgnored = []
    }

    /// Creates an Ignore instance from an array of pattern strings. It also ignores
    /// `.files`, `.filesignore` and the temporary files an interrupted copy can leave, in any
    /// case, and no negation such as `!.files` includes them again: a source folder can't
    /// sync its own settings into the destination, where the next run trusts them. On a
    /// case-insensitive volume the next run reads `.Files` as `.files`, so case can't matter.
    public init(patterns: [String]) {
        self.patterns = patterns.compactMap { Pattern(line: $0) }
        self.alwaysIgnored = [
            ".filesignore", ".files", "*\(temporaryFileMarker)", "*\(temporaryFileMarker).*",
        ].compactMap { Pattern(line: $0, ignoringCase: true) }
    }

    /// Loads ignore patterns from .filesignore files from home directory and left and right directories
    public static func load(leftPath: String, rightPath: String) async -> Ignore {
        var filePaths: [String] = []

        filePaths.append(
            URL.homeDirectory.appending(path: ".filesignore").path(percentEncoded: false))

        filePaths.append(
            URL(fileURLWithPath: leftPath)
                .appendingPathComponent(".filesignore")
                .path(percentEncoded: false)
        )

        filePaths.append(
            URL(fileURLWithPath: rightPath)
                .appendingPathComponent(".filesignore")
                .path(percentEncoded: false)
        )

        // Load all files in parallel
        let allPatternArrays = await withTaskGroup(of: (Int, String, [String]?).self) { group in
            for (index, path) in filePaths.enumerated() {
                group.addTask {
                    let patterns = await loadPatternsFromFile(path)
                    return (index, path, patterns)
                }
            }

            var results: [(Int, String, [String]?)] = []
            for await result in group {
                results.append(result)
            }
            return results
        }

        let sortedResults = allPatternArrays.sorted { $0.0 < $1.0 }
        let allPatterns = sortedResults.compactMap(\.2).flatMap { $0 }

        var ignore = Ignore(patterns: allPatterns)
        for (_, path, patterns) in sortedResults {
            if patterns != nil {
                ignore.loadedFiles.append(path)
            }
        }

        return ignore
    }

    /// Loads patterns from a .filesignore file asynchronously
    @concurrent
    private static func loadPatternsFromFile(_ path: String) async -> [String]? {
        await Task.detached {
            guard var content = try? String(contentsOfFile: path, encoding: .utf8) else {
                return nil
            }
            // Foundation keeps a byte order mark on some platforms
            if content.hasPrefix("\u{FEFF}") {
                content.removeFirst()
            }
            return content.components(separatedBy: .newlines)
        }.value
    }

    fileprivate static func asciiLowercased(_ byte: UInt8) -> UInt8 {
        (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
    }

    /// Checks if a file should be ignored
    public func shouldIgnore(_ relativePath: String, isDirectory: Bool = false) -> Bool {
        if alwaysIgnored.contains(where: { $0.matches(relativePath, isDirectory: isDirectory) }) {
            return true
        }

        var ignored = false

        for pattern in patterns {
            if pattern.matches(relativePath, isDirectory: isDirectory) {
                ignored = !pattern.isNegation
            }
        }

        return ignored
    }
}

extension UnsafeBufferPointer<UInt8> {
    /// Whether `bytes` appear in the buffer one after another
    fileprivate func contains(bytes: [UInt8]) -> Bool {
        guard let first = bytes.first, bytes.count <= count else {
            return false
        }
        return (0...(count - bytes.count)).contains { start in
            self[start] == first && self[start..<(start + bytes.count)].elementsEqual(bytes)
        }
    }

    /// Whether `bytes`, lowercase, appear in the buffer one after another, with its ASCII
    /// letters in either case
    fileprivate func containsIgnoringASCIICase(bytes: [UInt8]) -> Bool {
        guard bytes.count <= count else {
            return false
        }
        return (0...(count - bytes.count)).contains { start in
            self[start..<(start + bytes.count)].lazy.map(Ignore.asciiLowercased).elementsEqual(
                bytes)
        }
    }
}
