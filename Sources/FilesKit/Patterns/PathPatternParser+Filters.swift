extension PathPatternParser {
    /// Parses the filters of a tag and the text after them.
    ///
    /// Examples of filters are `:pad(3)` and `:lowercase`. A tag can have several.
    ///
    /// - Parameters:
    ///   - tag: The tag before the filters.
    ///   - brace: The index of the opening brace, for an error message.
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

    /// Parses the name of a filter. The letter case does not matter.
    private mutating func name(for tag: PathTag) -> Result<TagFilter, PathPatternError> {
        let start = index
        while let character = next, character.isLetter { index += 1 }
        let name = String(characters[start..<index])
        guard let filter = TagFilter(rawValue: name.lowercased()) else {
            return failure(.unknownFilter(name), at: start)
        }
        return filter.tags.contains(tag)
            ? .success(filter) : failure(.unsupportedFilter(filter, tag), at: start)
    }

    /// Parses the value of a filter and adds the filter to a tag.
    ///
    /// If a filter for numbers occurs twice, the last one counts. Filters for text apply one after
    /// the other.
    private mutating func add(_ filter: TagFilter, to filtered: inout FilteredTag) -> Result<
        Void, PathPatternError
    > {
        switch filter {
            case .pad: number(of: filter).map { filtered.digits = $0 }
            case .greaterThan: number(of: filter).map { filtered.moreThan = $0 }
            case .lessThan: number(of: filter).map { filtered.lessThan = $0 }
            case .equalTo: number(of: filter).map { filtered.exactly = $0 }
            case .first: number(of: filter).map { filtered.texts.append(.first($0)) }
            case .last: number(of: filter).map { filtered.texts.append(.last($0)) }
            case .truncate: number(of: filter).map { filtered.texts.append(.truncate($0)) }
            case .replace: texts(of: filter).map { filtered.texts.append(.replace($0, $1)) }
            case .titlecase: nothing(of: filter).map { filtered.texts.append(.letters(.title)) }
            case .lowercase: nothing(of: filter).map { filtered.texts.append(.letters(.lower)) }
            case .uppercase: nothing(of: filter).map { filtered.texts.append(.letters(.upper)) }
        }
    }

    /// Parses a number in parentheses, such as `(3)`.
    private mutating func number(of filter: TagFilter) -> Result<Int, PathPatternError> {
        let start = index
        guard let number = digits().flatMap({ Int($0) }),
            filter.numbers?.contains(number) ?? true
        else {
            return failure(.invalidFilterNumber(filter), at: start)
        }
        return .success(number)
    }

    /// Makes sure that a filter has no value.
    ///
    /// Both `()` and `(3)` are errors. Other text in parentheses, such as `(live)`, belongs to the
    /// text after the filter.
    private mutating func nothing(of filter: TagFilter) -> Result<Void, PathPatternError> {
        let start = index
        guard digits() == nil else {
            return failure(.unexpectedFilterValue(filter), at: start)
        }
        index = start
        return .success(())
    }

    /// Parses digits in parentheses.
    ///
    /// - Returns: The digits, which are empty for `()`, or `nil` if there is something else.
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

    /// Parses two texts in parentheses, such as `(_, -)` or `("The ", "")`.
    ///
    /// The second text becomes a part of a name, so it cannot contain a `/`.
    private mutating func texts(of filter: TagFilter) -> Result<(String, String), PathPatternError>
    {
        let start = index
        guard next == "(" else {
            return failure(.invalidFilterTexts(filter), at: start)
        }
        index += 1
        return text(of: filter, openedAt: start, allowsSlash: true).flatMap { old in
            guard next == ",", !old.isEmpty else {
                return failure(.invalidFilterTexts(filter), at: start)
            }
            index += 1
            return text(of: filter, openedAt: start, allowsSlash: false).flatMap { new in
                guard next == ")" else {
                    return failure(.invalidFilterTexts(filter), at: start)
                }
                index += 1
                return .success((old, new))
            }
        }
    }

    /// Parses one text in the parentheses of a filter.
    ///
    /// A text in quotes keeps all its spaces. A text without quotes loses the spaces at both ends.
    ///
    /// - Parameters:
    ///   - filter: The filter, for an error message.
    ///   - parenthesis: The index of the opening parenthesis, for an error message.
    ///   - allowsSlash: Pass `true` if the text can contain a `/`.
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
                case "{", "}", "\"": return failure(.invalidFilterTexts(filter), at: parenthesis)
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

    /// Parses the text after the filters, up to the next `|` or `}`. The text keeps its spaces.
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
