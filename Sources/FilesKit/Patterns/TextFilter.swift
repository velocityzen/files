/// A change to the text of a tag.
///
/// Lengths count characters as a person sees them, so a filter never cuts an accent or an emoji.
enum TextFilter: Sendable, Equatable {
    /// Changes the letter case.
    case letters(LetterCase)
    /// Keeps this many characters from the start.
    case first(Int)
    /// Keeps this many characters from the end.
    case last(Int)
    /// Keeps the whole words that fit in this many characters.
    case truncate(Int)
    /// Replaces each occurrence of the first text with the second text.
    case replace(String, String)

    /// Returns the text after the change.
    func applied(to text: String) -> String {
        switch self {
            case .letters(let letterCase): letterCase.applied(to: text)
            case .first(let count): String(text.prefix(count))
            case .last(let count): String(text.suffix(count))
            case .truncate(let count): Self.words(of: text, in: count)
            case .replace(let old, let new): text.replacing(old, with: new)
        }
    }

    /// Returns the whole words at the start of a text that fit in a number of characters.
    ///
    /// If the first word is too long, the result is the start of that word, because an empty text
    /// cannot name a file.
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
