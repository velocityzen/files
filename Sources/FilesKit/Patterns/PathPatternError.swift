import Foundation

/// An error in the text of a ``PathPattern``.
public struct PathPatternError: Error, Sendable, Equatable, LocalizedError {
    /// The problem that a parser found in a pattern.
    public enum Problem: Sendable, Equatable {
        /// The pattern has no text.
        case empty
        /// Files of this kind have no tag with this name.
        case unknownTag(String, MediaKind)
        /// The name of a tag is missing in the braces, as in `{}`.
        case missingTag
        /// A `{` has no `}` after it.
        case unclosedBrace
        /// A `}` has no `{` before it.
        case unopenedBrace
        /// A text in quotes has no closing quote.
        case unclosedQuote
        /// The text in quotes is not the last part in the braces, as in `{"Singles"|album}`.
        case textNotLast
        /// This character has no meaning after a `\`.
        case unknownEscape(Character)
        /// There is no filter with this name.
        case unknownFilter(String)
        /// The tag cannot have this filter. For example, `pad` is only for numbers.
        case unsupportedFilter(TagFilter, PathTag)
        /// The filter needs a number in parentheses, but there is none, or it is out of range.
        case invalidFilterNumber(TagFilter)
        /// The filter has parentheses, but it takes no value.
        case unexpectedFilterValue(TagFilter)
        /// The filter needs two texts in parentheses, but one is missing, or the first is empty.
        case invalidFilterTexts(TagFilter)
        /// The text after a filter contains a quote without a `\` before it.
        case quoteAfterFilter
        /// The name of a folder or the file is empty.
        case emptyName
        /// The name of a folder or the file starts with a dot, so the item is hidden.
        case hiddenName
        /// The braces contain a `/`. A folder can only start outside the braces.
        case slashInBraces
        /// The pattern ends with a `/`, so it has no file name.
        case slashAtEnd
    }

    /// The problem in the pattern.
    public let problem: Problem
    /// The position of the character at which the problem is. The first character is 1.
    public let position: Int

    /// A description of the problem with its position.
    public var errorDescription: String? {
        "\(problem.description) (character \(position))"
    }
}

extension PathPatternError.Problem: CustomStringConvertible {
    /// A description of the problem, usually with a hint that helps to correct it.
    public var description: String {
        switch self {
            case .empty: "the pattern is empty"
            case .unknownTag(let name, let kind):
                "unknown tag {\(name)}. " + PathTag.hint(for: name, in: kind)
            case .missingTag: "a tag name is missing in the braces"
            case .unclosedBrace: "`{` has no `}` after it. Write `\\{` for the character itself"
            case .unopenedBrace: "`}` has no `{` before it. Write `\\}` for the character itself"
            case .unclosedQuote: "the text in quotes has no closing quote"
            case .textNotLast: "the text in quotes is not the last part in the braces"
            case .unknownEscape(let character):
                "`\\\(character)` has no meaning. A `\\` goes before `{`, `}`, `\"`, `#` or `\\`"
            case .unknownFilter(let name):
                "unknown filter `\(name)`. " + TagFilter.hint(for: name)
            case .unsupportedFilter(let filter, let tag):
                "`\(filter.rawValue)` has no meaning for {\(tag.rawValue)}. It is for "
                    + filter.purpose
            case .invalidFilterNumber(let filter):
                "`\(filter.rawValue)` needs a number"
                    + (filter.numbers.map { " from \($0.lowerBound) to \($0.upperBound)" } ?? "")
                    + " in parentheses, as in \(filter.example)"
            case .unexpectedFilterValue(let filter):
                "`\(filter.rawValue)` takes no parentheses. Write \(filter.example)"
            case .invalidFilterTexts(let filter):
                "`\(filter.rawValue)` needs a text to look for and a new one in parentheses, as in "
                    + "\(filter.example). A text with a comma, or with a space at an end, needs"
                    + " quotes"
            case .quoteAfterFilter:
                "the text after a filter has no quotes. Write `\\\"` for the character itself"
            case .emptyName: "a folder or file name is empty"
            case .hiddenName: "a folder or file name starts with a dot"
            case .slashInBraces: "a `/` in braces makes no folder. Put it outside the braces"
            case .slashAtEnd: "the pattern ends in `/` and has no file name"
        }
    }
}

extension PathTag {
    /// Returns a hint for a tag that does not exist.
    ///
    /// The hint is the tag that the user probably meant, or else a list of all tags of the kind.
    fileprivate static func hint(for name: String, in kind: MediaKind) -> String {
        let names = tags(of: kind).map(\.rawValue)
        let kinds = MediaKind.allCases.filter { tags(of: $0).map(\.rawValue).contains(name) }
        let all = "The \(kind.rawValue) tags are \(names.joined(separator: ", "))"
        guard kinds.isEmpty else {
            return "It is a tag of \(kinds.map(\.plural).joined(separator: " and ")). \(all)"
        }
        return name.misspelled(oneOf: names).map { "Did you mean {\($0)}?" } ?? all
    }
}

extension MediaKind {
    /// The name of the kind in the plural, for a message.
    fileprivate var plural: String {
        switch self {
            case .image: "images"
            case .music: "music files"
            case .video: "videos"
        }
    }
}

extension TagFilter {
    /// Returns a hint for a filter that does not exist.
    ///
    /// The hint is the filter that the user probably meant, or else a list of all filters.
    fileprivate static func hint(for name: String) -> String {
        name.misspelled(oneOf: allCases.map(\.rawValue))
            .map { "Did you mean `\($0)`?" }
            ?? "The filters are \(allCases.map(\.example).joined(separator: ", "))"
    }

    /// The values that can have this filter, for a message.
    fileprivate var purpose: String {
        switch self {
            case .pad: "numbers, such as {track} and {month}"
            case .greaterThan, .lessThan, .equalTo: "{track} and {disc}"
            case .titlecase, .lowercase, .uppercase, .first, .last, .truncate, .replace:
                "texts, such as {title} and {artist}"
        }
    }

    /// An example of the filter in a pattern, for a message.
    fileprivate var example: String {
        switch self {
            case .pad: "`{track:pad(3)}`"
            case .greaterThan: "`{disc:gt(1)}`"
            case .lessThan: "`{track:lt(100)}`"
            case .equalTo: "`{disc:eq(1)}`"
            case .titlecase, .lowercase, .uppercase: "`{title:\(rawValue)}`"
            case .first: "`{artist:first(1)}`"
            case .last: "`{file:last(4)}`"
            case .truncate: "`{title:truncate(40)}`"
            case .replace: "`{title:replace(\"_\", \" \")}`"
        }
    }
}
