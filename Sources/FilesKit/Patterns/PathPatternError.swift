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
        /// A filter for numbers after a text, one for texts after a number, or one for totals
        /// after a number that has none
        case filterForOtherTag(TagFilter, PathTag)
        /// No number in parentheses after a filter, or one that makes no sense
        case filterNumber(TagFilter)
        /// A number in parentheses, or nothing in them, after a filter that takes none
        case filterWithoutNumber(TagFilter)
        /// No two texts in parentheses after a filter, or nothing to look for
        case filterTexts(TagFilter)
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
            case .filterForOtherTag(let filter, let tag):
                "`\(filter.rawValue)` has no meaning for {\(tag.rawValue)}. It is for "
                    + filter.purpose
            case .filterNumber(let filter):
                "`\(filter.rawValue)` needs a number"
                    + (filter.numbers.map { " from \($0.lowerBound) to \($0.upperBound)" } ?? "")
                    + " in parentheses, as in \(filter.example)"
            case .filterWithoutNumber(let filter):
                "`\(filter.rawValue)` takes no parentheses. Write \(filter.example)"
            case .filterTexts(let filter):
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
    /// The tag that was meant, or else all the right ones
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
    fileprivate var plural: String {
        switch self {
            case .image: "images"
            case .music: "music files"
            case .video: "videos"
        }
    }
}

extension TagFilter {
    /// The filter that was meant, or else all of them
    fileprivate static func hint(for name: String) -> String {
        name.misspelled(oneOf: allCases.map(\.rawValue))
            .map { "Did you mean `\($0)`?" }
            ?? "The filters are \(allCases.map(\.example).joined(separator: ", "))"
    }

    fileprivate var purpose: String {
        switch self {
            case .pad: "numbers, such as {track} and {month}"
            case .gt, .lt, .eq: "{track} and {disc}"
            case .titlecase, .lowercase, .uppercase, .first, .last, .truncate, .replace:
                "texts, such as {title} and {artist}"
        }
    }

    fileprivate var example: String {
        switch self {
            case .pad: "`{track:pad(3)}`"
            case .gt: "`{disc:gt(1)}`"
            case .lt: "`{track:lt(100)}`"
            case .eq: "`{disc:eq(1)}`"
            case .titlecase, .lowercase, .uppercase: "`{title:\(rawValue)}`"
            case .first: "`{artist:first(1)}`"
            case .last: "`{file:last(4)}`"
            case .truncate: "`{title:truncate(40)}`"
            case .replace: "`{title:replace(\"_\", \" \")}`"
        }
    }
}
