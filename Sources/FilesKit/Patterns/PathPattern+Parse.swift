import Foundation

extension PathPattern {
    /// Parses the text of a pattern.
    ///
    /// ```swift
    /// PathPattern.parse("{year}/{month}/{file}", for: .image)
    /// ```
    ///
    /// - Parameters:
    ///   - text: The pattern. See ``PathPattern`` for its syntax.
    ///   - kind: The kind of files for which the pattern is. It decides which tags are permitted.
    /// - Returns: The pattern, or an error with the first problem and its position in the text.
    public static func parse(_ text: String, for kind: MediaKind) -> Result<
        PathPattern, PathPatternError
    > {
        var parser = PathPatternParser(text, kind: kind)
        return parser.names().map {
            PathPattern(kind: kind, description: text, names: $0)
        }
    }
}

/// Parses a pattern one character at a time.
///
/// Swift combines a `/` or a brace and an accent after it to one `Character`. The parser reads such
/// a character as text, not as a part of the syntax.
struct PathPatternParser {
    typealias Part = PathPattern.Part

    let characters: [Character]
    let kind: MediaKind
    /// The index of the next character to read.
    var index = 0

    /// Creates a parser for the text of a pattern.
    init(_ text: String, kind: MediaKind) {
        self.characters = Array(text)
        self.kind = kind
    }

    /// The next character, or `nil` at the end of the pattern.
    var next: Character? {
        characters.indices.contains(index) ? characters[index] : nil
    }

    /// Makes a failure for a problem.
    ///
    /// - Parameters:
    ///   - problem: The problem.
    ///   - position: The index of the character, counted from 0. The error counts from 1.
    func failure<Value>(_ problem: PathPatternError.Problem, at position: Int)
        -> Result<Value, PathPatternError>
    {
        .failure(PathPatternError(problem: problem, position: position + 1))
    }

    /// Parses all folder names and the file name.
    mutating func names() -> Result<[[PathPattern.Part]], PathPatternError> {
        guard !characters.isEmpty else {
            return failure(.empty, at: 0)
        }
        var names: [[Part]] = []
        while true {
            let start = index
            switch name() {
                case .failure(let error): return .failure(error)
                case .success(let parts):
                    if start == characters.count {
                        return failure(.slashAtEnd, at: start - 1)
                    }
                    if parts.allSatisfy(\.isBlank) {
                        return failure(.emptyName, at: start)
                    }
                    if parts.startsWithDot {
                        return failure(.hiddenName, at: start)
                    }
                    names.append(parts)
            }
            guard next == "/" else {
                return .success(names)
            }
            index += 1
        }
    }

    /// Parses one name, up to the next `/` or the end of the pattern.
    private mutating func name() -> Result<[Part], PathPatternError> {
        var parts: [Part] = []
        var text = ""
        func withText() -> [Part] { text.isEmpty ? parts : parts + [.text(text)] }

        while let character = next, character != "/" {
            switch character {
                case "{":
                    switch braces() {
                        case .failure(let error): return .failure(error)
                        case .success(let part):
                            parts = withText() + [part]
                            text = ""
                    }
                case "}": return failure(.unopenedBrace, at: index)
                case "\\":
                    switch escaped() {
                        case .failure(let error): return .failure(error)
                        case .success(let character): text.append(character)
                    }
                default:
                    text.append(character)
                    index += 1
            }
        }
        return .success(withText())
    }

    /// Parses a `\` and returns the character after it.
    mutating func escaped() -> Result<Character, PathPatternError> {
        let start = index
        index += 1
        guard let character = next, ["{", "}", "\\", "\"", "#"].contains(character) else {
            return failure(.unknownEscape(next ?? " "), at: start)
        }
        index += 1
        return .success(character)
    }

    /// Moves to the next character that is not a space.
    mutating func skipSpaces() {
        while next == " " { index += 1 }
    }
}

extension PathPattern.Part {
    /// A Boolean value that indicates whether the part is a text with only white space.
    fileprivate var isBlank: Bool {
        switch self {
            case .text(let text): text.trimmingSpaces().isEmpty
            case .tags: false
        }
    }
}

extension [PathPattern.Part] {
    /// A Boolean value that indicates whether the name starts with a dot for each file.
    fileprivate var startsWithDot: Bool {
        guard case .text(let text) = first else {
            return false
        }
        return text.trimmingSpaces().hasPrefix(".")
    }
}

extension String {
    /// Returns the text without white space at both ends.
    func trimmingSpaces() -> String {
        trimmingCharacters(in: .whitespaces)
    }
}
