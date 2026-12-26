/// A change to the text of a tag. Lengths count whole characters, as a reader does, so no
/// accent and no emoji is cut in two.
enum TextFilter: Sendable, Equatable {
    case letters(LetterCase)
    case first(Int)
    case last(Int)
    /// As many whole words from the start as fit in this many characters
    case truncate(Int)
    /// Puts the second text in each place of the first
    case replace(String, String)

    func applied(to text: String) -> String {
        switch self {
            case .letters(let letterCase): letterCase.applied(to: text)
            case .first(let count): String(text.prefix(count))
            case .last(let count): String(text.suffix(count))
            case .truncate(let count): Self.words(of: text, in: count)
            case .replace(let old, let new): text.replacing(old, with: new)
        }
    }

    /// A text without spaces, or with a first word that is too long, is cut in that word: a
    /// name with no text says less
    private static func words(of text: String, in count: Int) -> String {
        let start = text.prefix(count)
        guard start.endIndex < text.endIndex else {
            return text
        }
        let isWordEnd = text[start.endIndex].isWhitespace
        let words =
            isWordEnd ? start : start.lastIndex(where: \.isWhitespace).map { start[..<$0] } ?? start
        guard let last = words.lastIndex(where: { !$0.isWhitespace }) else {
            return String(start)
        }
        return String(words[...last])
    }
}
