extension PathPatternParser {
    /// `:pad(3)`, `:lowercase` or several of them, and the text after the last
    mutating func filters(of tag: PathTag, openedAt brace: Int) -> Result<
        FilteredTag, PathPatternError
    > {
        var filtered = FilteredTag(tag: tag)
        while next == ":" {
            index += 1
            skipSpaces()
            guard next != nil else {
                return failure(.unclosedBrace, at: brace)
            }
            if case .failure(let error) = name(for: tag).flatMap({ add($0, to: &filtered) }) {
                return .failure(error)
            }
        }
        return suffix(openedAt: brace).map { text in
            filtered.suffix = text
            return filtered
        }
    }

    /// A filter by its name, in small or capital letters
    private mutating func name(for tag: PathTag) -> Result<TagFilter, PathPatternError> {
        let start = index
        while let character = next, character.isLetter { index += 1 }
        let name = String(characters[start..<index])
        guard let filter = TagFilter(rawValue: name.lowercased()) else {
            return failure(.unknownFilter(name), at: start)
        }
        return filter.tags.contains(tag)
            ? .success(filter) : failure(.filterForOtherTag(filter, tag), at: start)
    }

    /// Reads what is in the parentheses of a filter, if it has any. If a filter for numbers
    /// comes twice, the last one counts. Filters for texts all work, one after the other.
    private mutating func add(_ filter: TagFilter, to filtered: inout FilteredTag) -> Result<
        Void, PathPatternError
    > {
        switch filter {
            case .pad: number(of: filter).map { filtered.digits = $0 }
            case .gt: number(of: filter).map { filtered.moreThan = $0 }
            case .lt: number(of: filter).map { filtered.lessThan = $0 }
            case .eq: number(of: filter).map { filtered.exactly = $0 }
            case .first: number(of: filter).map { filtered.texts.append(.first($0)) }
            case .last: number(of: filter).map { filtered.texts.append(.last($0)) }
            case .truncate: number(of: filter).map { filtered.texts.append(.truncate($0)) }
            case .replace: texts(of: filter).map { filtered.texts.append(.replace($0, $1)) }
            case .titlecase: nothing(of: filter).map { filtered.texts.append(.letters(.title)) }
            case .lowercase: nothing(of: filter).map { filtered.texts.append(.letters(.lower)) }
            case .uppercase: nothing(of: filter).map { filtered.texts.append(.letters(.upper)) }
        }
    }

    /// `(3)`
    private mutating func number(of filter: TagFilter) -> Result<Int, PathPatternError> {
        let start = index
        guard let number = digits().flatMap({ Int($0) }),
            filter.numbers?.contains(number) ?? true
        else {
            return failure(.filterNumber(filter), at: start)
        }
        return .success(number)
    }

    /// No parentheses. `(live)` is text after the filter, but `()` and `(3)` are a mistake.
    private mutating func nothing(of filter: TagFilter) -> Result<Void, PathPatternError> {
        let start = index
        guard digits() == nil else {
            return failure(.filterWithoutNumber(filter), at: start)
        }
        index = start
        return .success(())
    }

    /// The digits in parentheses, which can be none, or nil if there is anything else
    private mutating func digits() -> String? {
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

    /// `(_, -)` or `("The ", "")`. The second text goes in a name, so it can't have a `/`.
    private mutating func texts(of filter: TagFilter) -> Result<(String, String), PathPatternError>
    {
        let start = index
        guard next == "(" else {
            return failure(.filterTexts(filter), at: start)
        }
        index += 1
        return text(of: filter, openedAt: start, allowsSlash: true).flatMap { old in
            guard next == ",", !old.isEmpty else {
                return failure(.filterTexts(filter), at: start)
            }
            index += 1
            return text(of: filter, openedAt: start, allowsSlash: false).flatMap { new in
                guard next == ")" else {
                    return failure(.filterTexts(filter), at: start)
                }
                index += 1
                return .success((old, new))
            }
        }
    }

    /// One text in the parentheses of a filter: in quotes with all its spaces, or without
    /// quotes and without the spaces around it
    private mutating func text(
        of filter: TagFilter, openedAt parenthesis: Int, allowsSlash: Bool
    ) -> Result<String, PathPatternError> {
        skipSpaces()
        guard next != "\"" else {
            let text = quoted(allowsSlash: allowsSlash)
            skipSpaces()
            return text
        }
        var text = ""
        while let character = next, character != ",", character != ")" {
            switch character {
                case "{", "}", "\"": return failure(.filterTexts(filter), at: parenthesis)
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
        return .success(text.trimmingSpaces())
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
}
