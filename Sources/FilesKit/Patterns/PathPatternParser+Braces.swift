extension PathPatternParser {
    /// Parses one pair of braces.
    ///
    /// The braces contain one or more tags with `|` between them, and a text in quotes can come
    /// last. Examples are `{album}`, `{album_artist|artist}`, `{album|"Singles"}` and
    /// `{disc:gt(1)-}`.
    mutating func braces() -> Result<Part, PathPatternError> {
        let start = index
        var tags: [FilteredTag] = []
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
                switch tag(openedAt: start) {
                    case .failure(let error): return .failure(error)
                    case .success(let tag): tags.append(tag)
                }
            }
            skipSpaces()
        } while next == "|"

        switch next {
            case "}":
                index += 1
                // A text needs no braces, so the user probably forgot the tag
                return tags.isEmpty
                    ? failure(.missingTag, at: start) : .success(.tags(tags, fallback: fallback))
            case nil: return failure(.unclosedBrace, at: start)
            case "/": return failure(.slashInBraces, at: index)
            // A tag always ends at a character of the syntax, so this comes after a quote
            default: return failure(.textNotLast, at: index)
        }
    }

    /// Parses the name of a tag and the filters after it.
    ///
    /// - Parameter brace: The index of the opening brace, for an error message.
    private mutating func tag(openedAt brace: Int) -> Result<FilteredTag, PathPatternError> {
        let start = index
        while let character = next, !["|", "}", "{", "/", "\"", ":"].contains(character) {
            index += 1
        }
        let name = String(characters[start..<index]).trimmingSpaces()
        guard !name.isEmpty else {
            return next == nil
                ? failure(.unclosedBrace, at: brace) : failure(.missingTag, at: start)
        }
        guard let tag = PathTag(rawValue: name), PathTag.tags(of: kind).contains(tag) else {
            return failure(.unknownTag(name, kind), at: start)
        }
        return next == ":" ? filters(of: tag, openedAt: brace) : .success(FilteredTag(tag: tag))
    }

    /// Parses a text in quotes.
    ///
    /// - Parameter allowsSlash: Pass `true` for a text to look for in a tag, such as `AC/DC`. A
    ///   text that becomes part of a name cannot contain a slash.
    mutating func quoted(allowsSlash: Bool = false) -> Result<String, PathPatternError> {
        let start = index
        index += 1
        var text = ""
        while let character = next {
            switch character {
                case "\"":
                    index += 1
                    return .success(text)
                case "/" where !allowsSlash: return failure(.slashInBraces, at: index)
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
}
