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
            case .emptyName: "a folder or file name is empty"
            case .hiddenName: "a folder or file name starts with a dot"
            case .slashInBraces: "a `/` in braces makes no folder. Put it outside the braces"
            case .slashAtEnd: "the pattern ends in `/` and has no file name"
        }
    }
}
