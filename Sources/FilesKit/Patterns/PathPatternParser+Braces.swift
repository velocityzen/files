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

    /// `:pad(3)`, `:lowercase` or several of them, and the text after the last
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
                case .success(let (filter, number)): filtered.add(filter, number)
            }
        }
        return suffix(openedAt: brace).map { text in
            filtered.suffix = text
            return filtered
        }
    }

    /// A filter by its name, in small or capital letters, and the number after it if it takes one
    private mutating func filter(for tag: PathTag) -> Result<(TagFilter, Int?), PathPatternError> {
        let start = index
        while let character = next, character.isLetter { index += 1 }
        let name = String(characters[start..<index])
        guard let filter = TagFilter(rawValue: name.lowercased()) else {
            return failure(.unknownFilter(name), at: start)
        }
        guard filter.tags.contains(tag) else {
            return failure(.filterForOtherTag(filter, tag), at: start)
        }
        let parenthesis = index
        let digits = parentheses()
        guard let numbers = filter.numbers else {
            // `(live)` is text after the filter, but `()` and `(3)` are a mistake
            guard digits == nil else {
                return failure(.filterWithoutNumber(filter), at: parenthesis)
            }
            index = parenthesis
            return .success((filter, nil))
        }
        guard let number = digits.flatMap({ Int($0) }), numbers.contains(number) else {
            return failure(.filterNumber(filter), at: parenthesis)
        }
        return .success((filter, number))
    }

    /// The digits in parentheses, which can be none, or nil if there is anything else
    private mutating func parentheses() -> String? {
        guard next == "(" else {
            return nil
        }
        index += 1
        let start = index
        while let character = next, character.isASCII, character.isNumber { index += 1 }
        guard next == ")" else {
            return nil
        }
        defer { index += 1 }
        return String(characters[start..<index])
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
