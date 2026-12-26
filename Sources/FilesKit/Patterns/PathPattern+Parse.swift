import Foundation

extension PathPattern {
    /// Reads a pattern: text, tags in braces, and `/` after each folder
    public static func parse(_ text: String, for kind: MediaKind) -> Result<
        PathPattern, PathPatternError
    > {
        var parser = PathPatternParser(text, kind: kind)
        return parser.names().map {
            PathPattern(kind: kind, description: text, names: $0)
        }
    }
}

/// Reads a pattern a character at a time. An accent after a `/` or a brace makes one
/// `Character` with it, which is then text and not a part of the language.
private struct PathPatternParser {
    private typealias Part = PathPattern.Part

    private let characters: [Character]
    private let kind: MediaKind
    private var index = 0

    init(_ text: String, kind: MediaKind) {
        self.characters = Array(text)
        self.kind = kind
    }

    private var next: Character? {
        characters.indices.contains(index) ? characters[index] : nil
    }

    private func failure<Value>(_ problem: PathPatternError.Problem, at position: Int)
        -> Result<Value, PathPatternError>
    {
        .failure(PathPatternError(problem: problem, position: position + 1))
    }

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

    /// The parts up to the next `/` or the end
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

    /// The character after a `\`
    private mutating func escaped() -> Result<Character, PathPatternError> {
        let start = index
        index += 1
        guard let character = next, ["{", "}", "\\", "\"", "#"].contains(character) else {
            return failure(.unknownEscape(next ?? " "), at: start)
        }
        index += 1
        return .success(character)
    }

    /// `{album}`, `{album_artist|artist}` or `{album|"Singles"}`
    private mutating func braces() -> Result<Part, PathPatternError> {
        let start = index
        var tags: [PathTag] = []
        var fallback: String?
        repeat {
            index += 1
            skipSpaces()
            if fallback != nil {
                return failure(.textNotLast, at: index - 1)
            }
            if next == "\"" {
                switch quoted() {
                    case .failure(let error): return .failure(error)
                    case .success(let text): fallback = text
                }
            } else {
                switch tag() {
                    case .failure(let error): return .failure(error)
                    case .success(let tag): tags.append(tag)
                }
            }
            skipSpaces()
        } while next == "|"

        switch next {
            case "}":
                index += 1
                // Text alone needs no braces, so a tag was forgotten
                return tags.isEmpty
                    ? failure(.missingTag, at: start) : .success(.tags(tags, fallback: fallback))
            case nil: return failure(.unclosedBrace, at: start)
            case "/": return failure(.slashInBraces, at: index)
            // A tag's name ends at a character of the language, so this is after a quote
            default: return failure(.textNotLast, at: index)
        }
    }

    private mutating func tag() -> Result<PathTag, PathPatternError> {
        let start = index
        while let character = next, !["|", "}", "{", "/", "\""].contains(character) {
            index += 1
        }
        let name = String(characters[start..<index]).trimmingSpaces()
        guard !name.isEmpty else {
            return next == nil
                ? failure(.unclosedBrace, at: start - 1) : failure(.missingTag, at: start)
        }
        guard let tag = PathTag(rawValue: name), PathTag.tags(of: kind).contains(tag) else {
            return failure(.unknownTag(name, kind), at: start)
        }
        return .success(tag)
    }

    private mutating func quoted() -> Result<String, PathPatternError> {
        let start = index
        index += 1
        var text = ""
        while let character = next {
            switch character {
                case "\"":
                    index += 1
                    return .success(text)
                case "/": return failure(.slashInBraces, at: index)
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
        return failure(.unclosedQuote, at: start)
    }

    private mutating func skipSpaces() {
        while next == " " { index += 1 }
    }
}

extension PathPattern.Part {
    fileprivate var isBlank: Bool {
        switch self {
            case .text(let text): text.trimmingSpaces().isEmpty
            case .tags: false
        }
    }
}

extension [PathPattern.Part] {
    /// Whether the name starts with a dot whatever the tags say
    fileprivate var startsWithDot: Bool {
        guard case .text(let text) = first else {
            return false
        }
        return text.trimmingSpaces().hasPrefix(".")
    }
}

extension String {
    fileprivate func trimmingSpaces() -> String {
        trimmingCharacters(in: .whitespaces)
    }
}
