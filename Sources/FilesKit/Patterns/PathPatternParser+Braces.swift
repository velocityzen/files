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

    /// `:pad(3)`, `:gt(1)` or both, and the text after the last of them
    private mutating func filters(of tag: PathTag, openedAt brace: Int) -> Result<
        FilteredTag, PathPatternError
    > {
        var filtered = FilteredTag(tag: tag)
        while next == ":" {
            index += 1
            skipSpaces()
            guard next != nil else {
                return failure(.unclosedBrace, at: brace)
            }
            switch filter(for: tag) {
                case .failure(let error): return .failure(error)
                case .success((.pad, let number)): filtered.digits = number
                case .success((.gt, let number)): filtered.moreThan = number
            }
        }
        return suffix(openedAt: brace).map { text in
            filtered.suffix = text
            return filtered
        }
    }

    private mutating func filter(for tag: PathTag) -> Result<(TagFilter, Int), PathPatternError> {
        let start = index
        while let character = next, character.isLetter { index += 1 }
        let name = String(characters[start..<index])
        guard let filter = TagFilter(rawValue: name) else {
            return failure(.unknownFilter(name), at: start)
        }
        guard filter.tags.contains(tag) else {
            return failure(.filterForOtherTag(filter, tag), at: start)
        }
        let parenthesis = index
        guard next == "(" else {
            return failure(.filterNumber(filter), at: parenthesis)
        }
        index += 1
        let digits = index
        while let character = next, character.isASCII, character.isNumber { index += 1 }
        guard next == ")", let number = Int(String(characters[digits..<index])),
            filter.numbers.contains(number)
        else {
            return failure(.filterNumber(filter), at: parenthesis)
        }
        index += 1
        return .success((filter, number))
    }

    /// The text up to the end of the braces or to the next choice, with its spaces
    private mutating func suffix(openedAt brace: Int) -> Result<String, PathPatternError> {
        var text = ""
        while let character = next, character != "|", character != "}" {
            switch character {
                case "{": return failure(.unclosedBrace, at: brace)
                case "/": return failure(.slashInBraces, at: index)
                case "\"": return failure(.quoteAfterFilter, at: index)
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
        return .success(text)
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
}
