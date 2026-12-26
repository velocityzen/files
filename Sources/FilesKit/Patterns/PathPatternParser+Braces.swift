extension PathPatternParser {
    /// `{album}`, `{album_artist|artist}`, `{album|"Singles"}` or `{disc:gt(1)-}`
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
                // Text alone needs no braces, so a tag was forgotten
                return tags.isEmpty
                    ? failure(.missingTag, at: start) : .success(.tags(tags, fallback: fallback))
            case nil: return failure(.unclosedBrace, at: start)
            case "/": return failure(.slashInBraces, at: index)
            // A tag's name ends at a character of the language, so this is after a quote
            default: return failure(.textNotLast, at: index)
        }
    }

    /// A tag's name, and the filters after it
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

    /// A text in quotes. A `/` makes no folder there, but a tag can have one: `AC/DC`.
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
