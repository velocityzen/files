import Foundation

/// What is wrong with a pattern, and where
public struct PathPatternError: Error, Sendable, Equatable, LocalizedError {
    public enum Problem: Sendable, Equatable {
        case empty
        case unknownTag(String, MediaKind)
        case missingTag
        case unclosedBrace
        case unopenedBrace
        case unclosedQuote
        /// Something other than the end of the braces after the text in quotes
        case textNotLast
        case unknownEscape(Character)
        case unknownFilter(String)
        /// A filter for numbers after a text, or one for totals after a number that has none
        case filterForOtherTag(TagFilter, PathTag)
        /// No number in parentheses after a filter, or one that makes no sense
        case filterNumber(TagFilter)
        case quoteAfterFilter
        case emptyName
        case hiddenName
        case slashInBraces
        case slashAtEnd
    }

    public let problem: Problem
    /// The character in the pattern, counted from 1
    public let position: Int

    public var errorDescription: String? {
        "\(problem.description) (character \(position))"
    }
}

extension PathPatternError.Problem: CustomStringConvertible {
    public var description: String {
        switch self {
            case .empty: "the pattern is empty"
            case .unknownTag(let name, let kind):
                "unknown tag {\(name)}. The \(kind.rawValue) tags are "
                    + PathTag.tags(of: kind).map(\.rawValue).joined(separator: ", ")
            case .missingTag: "a tag name is missing in the braces"
            case .unclosedBrace: "`{` has no `}` after it. Write `\\{` for the character itself"
            case .unopenedBrace: "`}` has no `{` before it. Write `\\}` for the character itself"
            case .unclosedQuote: "the text in quotes has no closing quote"
            case .textNotLast: "the text in quotes is not the last part in the braces"
            case .unknownEscape(let character):
                "`\\\(character)` has no meaning. A `\\` goes before `{`, `}`, `\"`, `#` or `\\`"
            case .unknownFilter(let name):
                "unknown filter `\(name)`. The filters are "
                    + TagFilter.allCases.map(\.example).joined(separator: " and ")
            case .filterForOtherTag(let filter, let tag):
                "`\(filter.rawValue)` has no meaning for {\(tag.rawValue)}. It is for "
                    + filter.purpose
            case .filterNumber(let filter):
                "`\(filter.rawValue)` needs a number from \(filter.numbers.lowerBound) to "
                    + "\(filter.numbers.upperBound) in parentheses, as in \(filter.example)"
            case .quoteAfterFilter:
                "the text after a filter has no quotes. Write `\\\"` for the character itself"
            case .emptyName: "a folder or file name is empty"
            case .hiddenName: "a folder or file name starts with a dot"
            case .slashInBraces: "a `/` in braces makes no folder. Put it outside the braces"
            case .slashAtEnd: "the pattern ends in `/` and has no file name"
        }
    }
}

extension TagFilter {
    fileprivate var purpose: String {
        switch self {
            case .pad: "numbers, such as {track} and {month}"
            case .gt: "{track} and {disc}"
        }
    }

    fileprivate var example: String {
        switch self {
            case .pad: "`{track:pad(3)}`"
            case .gt: "`{disc:gt(1)}`"
        }
    }
}
