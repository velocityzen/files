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
        let regex: NSRegularExpression
        /// UTF-8 of plain text every path the pattern matches contains, see `translate(_:)`
        let requiredText: [UInt8]

        init?(line: String) {
            var trimmed = line.trimmingCharacters(in: .whitespaces)

            // Skip empty lines and comments
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else {
                return nil
            }

            // Check for negation
            let isNegation = trimmed.hasPrefix("!")
            if isNegation {
                trimmed = String(trimmed.dropFirst())
            }

            // Check if pattern is directory-only
            let isDirectoryOnly = trimmed.hasSuffix("/")
            if isDirectoryOnly {
                trimmed = String(trimmed.dropLast())
            }

            self.original = line
            self.isNegation = isNegation
            self.isDirectoryOnly = isDirectoryOnly

            // Convert glob pattern to regex
            let (regexPattern, requiredText) = Self.translate(trimmed)
            // A file name can hold line breaks: `.` must match them too
            guard
                let regex = try? NSRegularExpression(
                    pattern: regexPattern, options: [.dotMatchesLineSeparators])
            else {
                return nil
            }

            self.regex = regex
            self.requiredText = Array(requiredText.utf8)
        }

        /// Converts a glob pattern to a regular expression pattern, and finds the longest run
        /// of plain text between its wildcards, which every path the pattern matches contains
        private static func translate(_ glob: String) -> (regex: String, requiredText: String) {
            var pattern = ""
            var runs = [""]
            var i = glob.startIndex

            // If pattern starts with /, it's relative to root
            let isRooted = glob.hasPrefix("/")
            if isRooted {
                i = glob.index(after: i)
                pattern = "^"
            }

            while i < glob.endIndex {
                let char = glob[i]

                switch char {
                    case "*":
                        runs.append("")
                        // Check for ** (matches any number of directories)
                        let nextIndex = glob.index(after: i)
                        if nextIndex < glob.endIndex && glob[nextIndex] == "*" {
                            // ** followed by / or at the end
                            let afterNext = glob.index(after: nextIndex)
                            if afterNext < glob.endIndex && glob[afterNext] == "/" {
                                // **/ matches zero or more directories
                                pattern += "(.*/|)"
                                i = afterNext
                            } else if afterNext >= glob.endIndex {
                                // ** at the end matches everything
                                pattern += ".*"
                                i = nextIndex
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

                    case ".":
                        pattern += "\\."
                        runs[runs.count - 1].append(char)

                    case "\\":
                        // Escape character; a trailing one escapes nothing
                        let escaped = glob.index(after: i)
                        guard escaped < glob.endIndex else {
                            break
                        }
                        i = escaped
                        pattern += NSRegularExpression.escapedPattern(for: String(glob[i]))
                        runs[runs.count - 1].append(glob[i])

                    default:
                        if char.isLetter || char.isNumber || char == "/" || char == "-"
                            || char == "_"
                        {
                            pattern.append(char)
                        } else {
                            pattern += NSRegularExpression.escapedPattern(for: String(char))
                        }
                        runs[runs.count - 1].append(char)
                }

                i = glob.index(after: i)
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
            // running the regular expression. Both compare code points exactly.
            if !requiredText.isEmpty,
                path.utf8.withContiguousStorageIfAvailable({ $0.contains(bytes: requiredText) })
                    == false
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
    /// `.files`, `.filesignore` and the temporary files an interrupted copy can leave, and no
    /// negation such as `!.files` includes them again: a source folder can't sync its own
    /// settings into the destination, where the next run trusts them.
    public init(patterns: [String]) {
        self.patterns = patterns.compactMap { Pattern(line: $0) }
        self.alwaysIgnored = [
            ".filesignore", ".files", "*\(temporaryFileMarker)", "*\(temporaryFileMarker).*",
        ].compactMap { Pattern(line: $0) }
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
}
